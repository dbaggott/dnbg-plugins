package push

import (
	"bytes"
	"encoding/base64"
	"slices"
	"strings"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

// maxPayload is Firebase's limit on a message's data, its keys included.
const maxPayload = 4096

// The longest each text of a card is sent, in characters.
const (
	maxText  = 160
	maxLabel = 40
)

// content returns what the notification of it shows.
func content(it inbox.Item) *inbox.CardContent {
	title := it.Agent.Title
	if title == "" {
		title = it.Agent.Address
	}
	line, _, _ := strings.Cut(strings.TrimSpace(it.Ask.Text), "\n")
	c := &inbox.CardContent{
		Title:   cut(title, maxLabel),
		Where:   cut(it.Agent.Where, maxLabel),
		Text:    cut(line, maxText),
		Command: it.Ask.Command,
		Buttons: []inbox.Button{},
	}
	// The operator reads the whole of what Merge runs before pressing it.
	if !it.Offers(inbox.ActMerge) {
		c.Command = cut(c.Command, maxText)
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

// payload returns s sealed for publicKey, as a message's data carries it. To
// fit, the oldest cards lose their content, and then, should the ids alone not
// fit, are left out.
func payload(s inbox.Snapshot, publicKey []byte) (string, error) {
	s.Cards = slices.Clone(s.Cards)
	for bare := 0; ; {
		var plain bytes.Buffer
		if err := inbox.WriteJSON(&plain, s); err != nil {
			return "", err
		}
		sealed, err := Seal(publicKey, plain.Bytes())
		if err != nil {
			return "", err
		}
		data := base64.StdEncoding.EncodeToString(sealed)
		if len(DataKey)+len(data) <= maxPayload {
			return data, nil
		}
		for bare < len(s.Cards) && s.Cards[bare].Content == nil {
			bare++
		}
		if bare < len(s.Cards) {
			s.Cards[bare].Content = nil
		} else {
			s.Cards = s.Cards[1:]
			bare--
		}
	}
}
