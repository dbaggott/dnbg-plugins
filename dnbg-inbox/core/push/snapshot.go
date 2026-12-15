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

// maxPayload is Firebase's limit on a message's data, its keys included.
const maxPayload = 4096

const (
	// maxLabel is the longest that an agent's title, its place and a button's
	// label are sent, in characters.
	maxLabel = 40
	// minText is what a card's ask and command are cut to, at the shortest,
	// before any card loses its content.
	minText = 160
)

// content returns what the notification of it shows.
func content(it inbox.Item) *inbox.CardContent {
	title := it.Agent.Title
	if title == "" {
		title = it.Agent.Address
	}
	c := &inbox.CardContent{
		Title:   cut(title, maxLabel),
		Where:   cut(it.Agent.Where, maxLabel),
		Text:    strings.TrimSpace(it.Ask.Text),
		Command: it.Ask.Command,
		Buttons: []inbox.Button{},
	}
	for _, a := range it.Actions {
		if a.Kind == inbox.ActionEffect && a.Scope == inbox.ScopeItem {
			c.Buttons = append(c.Buttons, inbox.Button{ID: a.ID, Label: cut(a.Label, maxLabel), Input: a.Input})
		}
	}
	return c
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

// shortened returns c with its ask and its command at most limit characters
// long. The operator reads the whole of what Merge runs before pressing it, so
// that command stays whole.
func shortened(c inbox.CardContent, limit int) *inbox.CardContent {
	c.Text = cut(c.Text, limit)
	if !slices.ContainsFunc(c.Buttons, func(b inbox.Button) bool { return b.ID == inbox.ActMerge }) {
		c.Command = cut(c.Command, limit)
	}
	return &c
}

// payload returns s sealed for publicKey, as a message's data carries it.
func payload(s inbox.Snapshot, publicKey []byte) (string, error) {
	// Sealing adds the same number of bytes to every text.
	empty, err := Seal(publicKey, nil)
	if err != nil {
		return "", err
	}
	room := base64.StdEncoding.DecodedLen((maxPayload-len(DataKey))/4*4) - len(empty)
	plain, err := fit(s, room)
	if err != nil {
		return "", err
	}
	sealed, err := Seal(publicKey, plain)
	if err != nil {
		return "", err
	}
	return base64.StdEncoding.EncodeToString(sealed), nil
}

// fit returns s as JSON of at most room bytes. As far as it has to, it first
// shortens the cards' texts, then takes the cards' contents away, and then
// leaves cards out, each time from the oldest card on, so that a new card's ask
// is never cut to keep an old one whole.
func fit(s inbox.Snapshot, room int) ([]byte, error) {
	s.Cards = slices.Clone(s.Cards)
	var plain bytes.Buffer
	var err error
	fits := func() bool {
		plain.Reset()
		err = inbox.WriteJSON(&plain, s)
		return err != nil || plain.Len() <= room
	}
	for i := 0; i < len(s.Cards) && !fits(); i++ {
		whole := s.Cards[i].Content
		if whole == nil {
			continue
		}
		longest := max(utf8.RuneCountInString(whole.Text), utf8.RuneCountInString(whole.Command), minText)
		less := sort.Search(longest-minText, func(less int) bool {
			s.Cards[i].Content = shortened(*whole, longest-less)
			return fits()
		})
		s.Cards[i].Content = shortened(*whole, longest-less)
	}
	for i := 0; i < len(s.Cards) && !fits(); i++ {
		s.Cards[i].Content = nil
	}
	for len(s.Cards) > 0 && !fits() {
		s.Cards = s.Cards[1:]
		s.LeftOut++
	}
	if !fits() {
		return nil, fmt.Errorf("a snapshot with no cards takes %d bytes, and a push has room for %d", plain.Len(), room)
	}
	return plain.Bytes(), err
}
