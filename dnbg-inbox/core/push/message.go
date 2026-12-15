package push

import (
	"bytes"
	"encoding/base64"
	"fmt"
	"slices"
	"sort"
	"strings"
	"unicode/utf8"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

const (
	// maxPayload is Firebase's limit on a message's data, its keys included.
	maxPayload = 4096
	// maxLabel is the longest that an agent's title, its place and a button's
	// label are sent, in characters.
	maxLabel = 40
	// maxText is the longest that a card's ask and its command are sent, in
	// characters. Android keeps no more of a notification's text.
	maxText = 1024
)

// sealer makes the messages of one phone.
type sealer struct {
	publicKey []byte
	// room is how many bytes a push can take before it is sealed.
	room int
}

func newSealer(publicKey []byte) (sealer, error) {
	// Sealing adds the same number of bytes to every text.
	empty, err := Seal(publicKey, nil)
	if err != nil {
		return sealer{}, err
	}
	return sealer{publicKey, base64.StdEncoding.DecodedLen((maxPayload-len(DataKey))/4*4) - len(empty)}, nil
}

// data returns p sealed, as a message's data carries it.
func (s sealer) data(p inbox.Push) (string, error) {
	plain, err := plain(p)
	if err != nil {
		return "", err
	}
	if len(plain) > s.room {
		return "", fmt.Errorf("a change takes %d bytes, and a push has room for %d", len(plain), s.room)
	}
	sealed, err := Seal(s.publicKey, plain)
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(sealed), nil
}

func (s sealer) fits(p inbox.Push) bool {
	plain, err := plain(p)
	return err == nil && len(plain) <= s.room
}

func plain(p inbox.Push) ([]byte, error) {
	var b bytes.Buffer
	err := inbox.WriteJSON(&b, p)
	return b.Bytes(), err
}

// withCard returns p with it as its card. Its ask and command are cut as far
// as it takes to fit, and it goes without its buttons when they alone do not.
func (s sealer) withCard(p inbox.Push, it inbox.Item) inbox.Push {
	for _, buttons := range [][]inbox.Button{buttonsOf(it), {}} {
		less := sort.Search(maxText-1, func(less int) bool {
			p.Card = pushCard(it, buttons, maxText-less)
			return s.fits(p)
		})
		p.Card = pushCard(it, buttons, maxText-less)
		if s.fits(p) {
			break
		}
	}
	return p
}

// withGone returns p with ids as the cards that are gone, as several pushes
// when they do not fit in one.
func (s sealer) withGone(p inbox.Push, ids []string) []inbox.Push {
	p.Gone = ids
	if len(ids) == 1 || s.fits(p) {
		return []inbox.Push{p}
	}
	half := len(ids) / 2
	return append(s.withGone(p, ids[:half]), s.withGone(p, ids[half:])...)
}

// pushCard returns what the notification of it shows, with buttons, and its
// ask and command at most limit characters long. The operator reads the whole
// of what Merge runs before pressing it, so a longer command goes, and Merge
// with it.
func pushCard(it inbox.Item, buttons []inbox.Button, limit int) *inbox.PushCard {
	title := it.Agent.Title
	if title == "" {
		title = it.Agent.Address
	}
	command := it.Ask.Command
	isMerge := func(b inbox.Button) bool { return b.ID == inbox.ActMerge }
	if utf8.RuneCountInString(command) > limit && slices.ContainsFunc(buttons, isMerge) {
		command = ""
		buttons = slices.DeleteFunc(slices.Clone(buttons), isMerge)
	}
	return &inbox.PushCard{
		ID:      it.ID,
		Title:   cut(title, maxLabel),
		Where:   cut(it.Agent.Where, maxLabel),
		Text:    cut(strings.TrimSpace(it.Ask.Text), limit),
		Command: cut(command, limit),
		Buttons: buttons,
	}
}

// buttonsOf returns the card's own effect actions.
func buttonsOf(it inbox.Item) []inbox.Button {
	buttons := []inbox.Button{}
	for _, a := range it.Actions {
		if a.Kind == inbox.ActionEffect && a.Scope == inbox.ScopeItem {
			buttons = append(buttons, inbox.Button{ID: a.ID, Label: cut(a.Label, maxLabel), Input: a.Input})
		}
	}
	return buttons
}

// cut returns s, or its start and an ellipsis when it is longer than limit
// characters.
func cut(s string, limit int) string {
	r := []rune(s)
	if len(r) <= limit {
		return s
	}
	return string(r[:limit-1]) + "…"
}
