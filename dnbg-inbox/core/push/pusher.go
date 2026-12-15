package push

import (
	"context"
	"errors"
	"log/slog"
	"maps"
	"slices"
	"sync"
	"time"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

// Sender hands a message to Firebase.
type Sender interface {
	Send(ctx context.Context, m Message) error
}

// Pusher tells each registered phone each change to this machine's cards. It
// owns what to push: the difference between the cards a phone was last sent
// and the ones there are.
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
	list *inbox.ItemList
}

// NewPusher returns the pusher of the machine with this tailnet name. With a
// nil sender it keeps the phones that register and sends them nothing.
func NewPusher(phones *Phones, sender Sender, machine string, now func() time.Time, log *slog.Logger) *Pusher {
	return &Pusher{phones: phones, sender: sender, machine: machine, now: now, log: log, wake: make(chan struct{}, 1)}
}

// NextRevision returns the revision of a changed list, once it is saved.
func (p *Pusher) NextRevision() (int64, error) { return p.phones.nextRevision(p.now()) }

// Listed gives the pusher the list now served. Run sends the phones what it
// changed.
func (p *Pusher) Listed(l inbox.ItemList) {
	p.mu.Lock()
	p.list = &l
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
			p.log.Warn("could not send a change to a phone; trying again with the next list", "error", err)
		}
		last = why
	}
}

// sync sends each phone the changes that bring it to the latest list. It
// returns the first failure of each phone's.
func (p *Pusher) sync(ctx context.Context) error {
	p.mu.Lock()
	l := p.list
	p.mu.Unlock()
	if l == nil {
		return nil
	}
	phones := p.phones.list()
	errs := make([]error, len(phones))
	var wg sync.WaitGroup
	for i, ph := range phones {
		wg.Go(func() { errs[i] = p.send(ctx, ph, *l) })
	}
	wg.Wait()
	return errors.Join(errs...)
}

// change is one push to a phone, and what its success changes in the record of
// the phone's cards.
type change struct {
	push inbox.Push
	high bool
	sent func(cards map[string]sentCard)
}

// send sends ph the changes that l brings, each on its own, so that one that
// fails or hangs holds up no other.
func (p *Pusher) send(ctx context.Context, ph phone, l inbox.ItemList) error {
	items, gone := changed(ph.Cards, l)
	if len(items) == 0 && len(gone) == 0 {
		return nil
	}
	s, err := newSealer(ph.PublicKey)
	if err != nil {
		return err
	}
	base := inbox.Push{Version: inbox.ProtocolVersion, Machine: p.machine, Revision: l.Revision}
	var changes []change
	for _, it := range items {
		changes = append(changes, change{s.withCard(base, it), !ph.Cards[it.ID].Brought, func(cards map[string]sentCard) {
			cards[it.ID] = sentCard{Brought: true, Buttons: buttonIDs(it)}
		}})
	}
	if len(gone) > 0 {
		for _, push := range s.withGone(base, gone) {
			changes = append(changes, change{push, false, func(cards map[string]sentCard) {
				for _, id := range push.Gone {
					delete(cards, id)
				}
			}})
		}
	}

	// Firebase can take a push whose answer is lost.
	err = p.phones.update(ph.RegisterRequest, func(cards map[string]sentCard) {
		for _, it := range items {
			c := cards[it.ID]
			c.Unanswered = true
			cards[it.ID] = c
		}
	})
	if err != nil {
		return err
	}
	errs := make([]error, len(changes))
	var wg sync.WaitGroup
	for i, c := range changes {
		wg.Go(func() {
			data, err := s.data(c.push)
			if err == nil {
				err = p.sender.Send(ctx, Message{Token: ph.Token, Data: data, High: c.high})
			}
			if err == nil {
				err = p.phones.update(ph.RegisterRequest, c.sent)
			}
			errs[i] = err
		})
	}
	wg.Wait()
	if slices.ContainsFunc(errs, func(err error) bool { return errors.Is(err, ErrUnregistered) }) {
		p.log.Info("dropped a phone that is no longer registered with Firebase")
		return p.phones.dropToken(ph.Token)
	}
	for _, err := range errs {
		if err != nil {
			return err
		}
	}
	return nil
}

// changed returns the items of l to send a phone that has cards: those that are
// new to it or whose buttons changed, and the ids of the cards that are gone.
// What l could not read counts as unchanged.
func changed(cards map[string]sentCard, l inbox.ItemList) (items []inbox.Item, gone []string) {
	unread := map[string]bool{}
	for _, u := range l.Unread {
		unread[u] = true
	}
	// An unread terminal's cards stay as they were, so it gains none, unless the
	// phone has none of them: a blocked agent must not go unseen.
	held := map[string]bool{}
	for id, c := range cards {
		if a := address(id); c.Brought && unread[a] {
			held[a] = true
		}
	}
	listed := map[string]bool{}
	for _, it := range l.Items {
		listed[it.ID] = true
		c := cards[it.ID]
		unchanged := c.Brought && (unread[it.ID] || !c.Unanswered && slices.Equal(c.Buttons, buttonIDs(it)))
		if !unchanged && !held[it.Agent.Address] {
			items = append(items, it)
		}
	}
	for _, id := range slices.Sorted(maps.Keys(cards)) {
		if !listed[id] && !unread[address(id)] {
			gone = append(gone, id)
		}
	}
	return items, gone
}

// address returns the terminal of the card id, which came from an item.
func address(id string) string {
	a, _, _, _, _ := inbox.ParseItemID(id)
	return a
}

func buttonIDs(it inbox.Item) []string {
	ids := []string{}
	for _, b := range buttonsOf(it) {
		ids = append(ids, b.ID)
	}
	return ids
}
