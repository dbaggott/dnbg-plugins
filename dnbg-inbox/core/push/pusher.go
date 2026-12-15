package push

import (
	"context"
	"errors"
	"log/slog"
	"reflect"
	"slices"
	"sync"
	"time"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

// Sender hands a message to Firebase.
type Sender interface {
	Send(ctx context.Context, m Message) error
}

// Pusher keeps each registered phone up to date with this machine's cards. It
// owns whether to push: when a phone's cards or their buttons differ from
// those it was last sent.
type Pusher struct {
	phones *Phones
	// sender is nil on a machine with no usable key, which sends nothing.
	sender  Sender
	machine string
	now     func() time.Time
	log     *slog.Logger

	// wake holds at most one pending sync.
	wake chan struct{}

	mu   sync.Mutex
	list *list
}

// list is one list of the cards, with the terminals it could not read.
type list struct {
	items  []inbox.Item
	unread map[string]bool
}

// NewPusher returns the pusher of the machine with this tailnet name. With a
// nil sender it keeps the phones that register and sends them nothing.
func NewPusher(phones *Phones, sender Sender, machine string, now func() time.Time, log *slog.Logger) *Pusher {
	return &Pusher{phones: phones, sender: sender, machine: machine, now: now, log: log, wake: make(chan struct{}, 1)}
}

// Listed gives the pusher the list just computed. The phones that need it are
// sent it by Run.
func (p *Pusher) Listed(items []inbox.Item, unread []inbox.UnreadTerminal) {
	l := &list{items: items, unread: map[string]bool{}}
	for _, u := range unread {
		l.unread[u.Address] = true
	}
	p.mu.Lock()
	p.list = l
	p.mu.Unlock()
	p.changed()
}

// Register adds or replaces a phone, which is then sent the cards.
func (p *Pusher) Register(r inbox.RegisterRequest) error {
	err := p.phones.Register(r)
	p.changed()
	return err
}

// Unregister drops a phone.
func (p *Pusher) Unregister(id string) error { return p.phones.Unregister(id) }

func (p *Pusher) changed() {
	select {
	case p.wake <- struct{}{}:
	default:
	}
}

// Run sends what the phones need after each list and registration, until ctx
// ends. A send that failed is tried again after the next.
func (p *Pusher) Run(ctx context.Context) {
	if p.sender == nil {
		return
	}
	last := ""
	for {
		select {
		case <-ctx.Done():
			return
		case <-p.wake:
		}
		err := p.sync(ctx)
		if ctx.Err() != nil {
			return
		}
		why := ""
		if err != nil {
			why = err.Error()
		}
		if why != last && err != nil {
			p.log.Warn("could not send the cards to a phone; trying again with the next list", "error", err)
		}
		last = why
	}
}

// sync sends each phone the latest list, when it differs from what that phone
// was last sent.
func (p *Pusher) sync(ctx context.Context) error {
	p.mu.Lock()
	l := p.list
	p.mu.Unlock()
	if l == nil {
		return nil
	}
	var errs []error
	for _, ph := range p.phones.list() {
		if err := p.send(ctx, ph, l); err != nil {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}

func (p *Pusher) send(ctx context.Context, ph phone, l *list) error {
	cards, sent := l.after(ph.Sent)
	if len(sent) == len(ph.Sent) && (len(sent) == 0 || reflect.DeepEqual(sent, ph.Sent)) {
		return nil
	}
	data, err := payload(inbox.Snapshot{Version: inbox.ProtocolVersion, Machine: p.machine, At: p.now().UnixMilli(), Cards: cards}, ph.PublicKey)
	if err != nil {
		return err
	}
	err = p.sender.Send(ctx, Message{Token: ph.Token, Data: data, High: anyNew(ph.Sent, sent)})
	if errors.Is(err, ErrUnregistered) {
		p.log.Info("dropped a phone that is no longer registered with Firebase")
		return p.phones.dropToken(ph.Token)
	}
	if err != nil {
		return err
	}
	return p.phones.sent(ph.RegisterRequest, sent)
}

// after returns the cards a phone should have now that was last sent before,
// in the order in which they first appeared, and what to record of them once
// they are sent. What the list could not read counts as unchanged, and goes
// without its content.
func (l *list) after(before []sentCard) ([]inbox.SnapshotCard, []sentCard) {
	now := map[string]inbox.Item{}
	for _, it := range l.items {
		now[it.ID] = it
	}
	cards, sent := []inbox.SnapshotCard{}, []sentCard{}
	had, held := map[string]bool{}, map[string]bool{}
	for _, b := range before {
		had[b.ID] = true
		it, listed := now[b.ID]
		address, _, _, _, _ := inbox.ParseItemID(b.ID)
		switch {
		case l.unread[address]:
			held[address] = true
			cards, sent = append(cards, inbox.SnapshotCard{ID: b.ID}), append(sent, b)
		case listed && it.MergeUnread && slices.Contains(b.Buttons, inbox.ActMerge):
			cards, sent = append(cards, inbox.SnapshotCard{ID: b.ID}), append(sent, b)
		case listed:
			c := content(it)
			cards, sent = append(cards, inbox.SnapshotCard{ID: b.ID, Content: c}), append(sent, sentCard{b.ID, buttonIDs(c)})
		}
	}
	for _, it := range l.items {
		// An unread terminal's cards stay as they were, so it gains none, unless
		// the phone has none of them: a blocked agent must not go unseen.
		if had[it.ID] || held[it.Agent.Address] {
			continue
		}
		c := content(it)
		cards, sent = append(cards, inbox.SnapshotCard{ID: it.ID, Content: c}), append(sent, sentCard{it.ID, buttonIDs(c)})
	}
	return cards, sent
}

func buttonIDs(c *inbox.CardContent) []string {
	ids := make([]string, len(c.Buttons))
	for i, b := range c.Buttons {
		ids[i] = b.ID
	}
	return ids
}

// anyNew reports whether now has a card that before has not.
func anyNew(before, now []sentCard) bool {
	return slices.ContainsFunc(now, func(n sentCard) bool {
		return !slices.ContainsFunc(before, func(b sentCard) bool { return b.ID == n.ID })
	})
}
