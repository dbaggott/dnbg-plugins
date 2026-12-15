package push

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/santhosh-tekuri/jsonschema/v6"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

const machine = "enoki.tail1234.ts.net"

// fakeFirebase keeps the messages it was handed, or fails each with err.
type fakeFirebase struct {
	got []Message
	err error
}

func (f *fakeFirebase) Send(_ context.Context, m Message) error {
	if f.err == nil {
		f.got = append(f.got, m)
	}
	return f.err
}

// take returns the messages handed since the last take.
func (f *fakeFirebase) take() []Message {
	got := f.got
	f.got = nil
	return got
}

type harness struct {
	*Pusher
	fcm  *fakeFirebase
	path string
}

// newHarness is a server start on the phones kept in path.
func newHarness(t *testing.T, path string) harness {
	t.Helper()
	phones, err := OpenPhones(path)
	if err != nil {
		t.Fatal(err)
	}
	fcm := &fakeFirebase{}
	clock := func() time.Time { return time.UnixMilli(1_800_000_000_000) }
	return harness{NewPusher(phones, fcm, machine, clock, slog.New(slog.DiscardHandler)), fcm, path}
}

// start is a first server start with ph registered.
func start(t *testing.T, ph testPhone) harness {
	t.Helper()
	h := newHarness(t, filepath.Join(t.TempDir(), "state", "phones.json"))
	if err := h.Register(ph.RegisterRequest); err != nil {
		t.Fatal(err)
	}
	return h
}

// push gives the pusher a list, sends what it calls for, and returns that.
func (h harness) push(t *testing.T, items []inbox.Item, unread ...inbox.UnreadTerminal) []Message {
	t.Helper()
	h.Listed(items, unread)
	if err := h.sync(t.Context()); err != nil && h.fcm.err == nil {
		t.Fatal(err)
	}
	return h.fcm.take()
}

// card is a question on the terminal that id begins with.
func card(id string, change ...func(*inbox.Item)) inbox.Item {
	address, _, _, _, _ := inbox.ParseItemID(id)
	it := inbox.Item{
		ID:    id,
		Agent: inbox.Agent{Address: address, Title: "orchard", Where: "orchard / 1"},
		Ask:   inbox.Ask{Kind: inbox.KindQuestion, Text: "Keep the old flag?\nIt is unused."},
		Actions: []inbox.Action{
			{ID: inbox.ActReply, Label: "Reply", Kind: inbox.ActionEffect, Scope: inbox.ScopeItem, Input: inbox.InputText},
			{ID: inbox.ActJump, Label: "Jump", Kind: inbox.ActionNavigate, Scope: inbox.ScopeAgent, Target: &inbox.Target{Terminal: address}},
			{ID: inbox.ActDismiss, Label: "Dismiss", Kind: inbox.ActionEffect, Scope: inbox.ScopeItem},
			{ID: inbox.ActSnoozeAgent, Label: "Snooze agent", Kind: inbox.ActionEffect, Scope: inbox.ScopeAgent, Input: inbox.InputDuration},
		},
	}
	for _, c := range change {
		c(&it)
	}
	return it
}

func withMerge(it *inbox.Item) {
	it.Ask = inbox.Ask{Kind: inbox.KindMerge, Text: "Merge it", Command: "gh pr merge 5"}
	it.Actions = append(it.Actions, inbox.Action{ID: inbox.ActMerge, Label: "Merge", Kind: inbox.ActionEffect, Scope: inbox.ScopeItem})
}

func cardIDs(s inbox.Snapshot) []string {
	ids := []string{}
	for _, c := range s.Cards {
		ids = append(ids, c.ID)
	}
	return ids
}

const (
	cardA = "t1:7:w1:a"
	cardB = "t2:7:w1:b"
	cardC = "t3:7:w1:c"
)

func TestPushesWhenTheCardsOrTheirButtonsChange(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	facts := func(value string) func(*inbox.Item) {
		return func(it *inbox.Item) {
			it.Subject = &inbox.Subject{URL: "https://github.com/o/r/pull/5", Facts: []inbox.Fact{{Name: "checks", Value: value}}}
		}
	}
	for _, step := range []struct {
		name  string
		items []inbox.Item
		// want is the cards pushed, nil for no push.
		want []string
		high bool
	}{
		{"nothing yet", nil, nil, false},
		{"a card arrives", []inbox.Item{card(cardA, facts("1 pending"))}, []string{cardA}, true},
		{"a fact changes", []inbox.Item{card(cardA, facts("1 passing"))}, nil, false},
		{"its buttons change", []inbox.Item{card(cardA, facts("1 passing"), withMerge)}, []string{cardA}, false},
		{"another arrives, listed first", []inbox.Item{card(cardB), card(cardA, withMerge)}, []string{cardA, cardB}, true},
		{"the same cards in another order", []inbox.Item{card(cardA, withMerge), card(cardB)}, nil, false},
		{"one is settled", []inbox.Item{card(cardB)}, []string{cardB}, false},
		{"one is settled as another arrives", []inbox.Item{card(cardC)}, []string{cardC}, true},
		{"the last is settled", nil, []string{}, false},
		{"still nothing", nil, nil, false},
	} {
		got := h.push(t, step.items)
		if step.want == nil {
			if len(got) != 0 {
				t.Errorf("%s: pushed %+v, want nothing", step.name, ph.snapshot(t, got[0].Data))
			}
			continue
		}
		if len(got) != 1 {
			t.Fatalf("%s: %d pushes, want 1", step.name, len(got))
		}
		s := ph.snapshot(t, got[0].Data)
		if !slices.Equal(cardIDs(s), step.want) || got[0].High != step.high || got[0].Token != ph.Token || s.Machine != machine || s.At != 1_800_000_000_000 {
			t.Errorf("%s: pushed %+v, high %v; want %q, high %v", step.name, s, got[0].High, step.want, step.high)
		}
	}
}

func TestAFailedSendIsTriedAgain(t *testing.T) {
	h := start(t, newPhone(t, "p"))
	h.fcm.err = errors.New("no network")
	h.push(t, []inbox.Item{card(cardA)})
	h.fcm.err = nil
	if got := h.push(t, []inbox.Item{card(cardA)}); len(got) != 1 || !got[0].High {
		t.Errorf("after a failed send: %+v, want the card again, high", got)
	}
	if got := h.push(t, []inbox.Item{card(cardA)}); len(got) != 0 {
		t.Errorf("after the send succeeded: %+v, want nothing", got)
	}
}

func TestAnUnregisteredPhoneIsDropped(t *testing.T) {
	h := start(t, newPhone(t, "p"))
	h.fcm.err = ErrUnregistered
	h.push(t, []inbox.Item{card(cardA)})
	h.fcm.err = nil
	if got := h.push(t, []inbox.Item{card(cardA), card(cardB)}); len(got) != 0 {
		t.Errorf("a dropped phone was sent %+v", got)
	}
	if kept := newHarness(t, h.path).phones.list(); len(kept) != 0 {
		t.Errorf("the file keeps %+v", kept)
	}
}

func TestARestartSendsOnlyWhatArrivedMeanwhile(t *testing.T) {
	ph := newPhone(t, "p")
	before := start(t, ph)
	before.push(t, []inbox.Item{card(cardA)})

	if got := newHarness(t, before.path).push(t, []inbox.Item{card(cardA)}); len(got) != 0 {
		t.Errorf("a card already sent was sent again: %+v", got)
	}
	got := newHarness(t, before.path).push(t, []inbox.Item{card(cardA), card(cardB)})
	if len(got) != 1 || !got[0].High || !slices.Equal(cardIDs(ph.snapshot(t, got[0].Data)), []string{cardA, cardB}) {
		t.Errorf("a card that arrived while the server was down: %+v, want one high push", got)
	}
}

func TestAnUnreadTerminalKeepsItsCards(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA), card(cardB)})
	unread := inbox.UnreadTerminal{Address: "t1", Err: errors.New("no answer")}
	if got := h.push(t, []inbox.Item{card(cardB)}, unread); len(got) != 0 {
		t.Fatalf("a failed read pushed %+v", got)
	}
	// Its blocked card without the picker that the screen would show.
	if got := h.push(t, []inbox.Item{card("t1:7:w1:blocked-1"), card(cardB)}, unread); len(got) != 0 {
		t.Fatalf("a failed read of the screen pushed %+v", got)
	}
	got := h.push(t, []inbox.Item{card(cardB), card(cardC)}, unread)
	if len(got) != 1 {
		t.Fatalf("%d pushes for another terminal's card, want 1", len(got))
	}
	s := ph.snapshot(t, got[0].Data)
	if !slices.Equal(cardIDs(s), []string{cardA, cardB, cardC}) || s.Cards[0].Content != nil || s.Cards[1].Content == nil {
		t.Errorf("pushed %+v, want the unread terminal's card by its id alone", s)
	}
	if got := h.push(t, []inbox.Item{card(cardA), card(cardB), card(cardC)}); len(got) != 0 {
		t.Errorf("the terminal read again pushed %+v", got)
	}
}

func TestABlockedAgentWhoseScreenCannotBeReadIsSent(t *testing.T) {
	h := start(t, newPhone(t, "p"))
	if got := h.push(t, []inbox.Item{card(cardA)}, inbox.UnreadTerminal{Address: "t1", Err: errors.New("no screen")}); len(got) != 1 {
		t.Errorf("%d pushes, want 1", len(got))
	}
}

func TestAFailedReadOfGitHubKeepsMerge(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA, withMerge)})
	unread := card(cardA, func(it *inbox.Item) { it.MergeUnread = true })
	if got := h.push(t, []inbox.Item{unread}); len(got) != 0 {
		t.Errorf("pushed %+v, want nothing", got)
	}
	got := h.push(t, []inbox.Item{unread, card(cardB)})
	if len(got) != 1 || ph.snapshot(t, got[0].Data).Cards[0].Content != nil {
		t.Errorf("another card's push says what the merge card shows: %+v", got)
	}
	if got := h.push(t, []inbox.Item{card(cardA), card(cardB)}); len(got) != 1 || got[0].High {
		t.Errorf("a pull request that can't be merged any more: %+v, want one normal push", got)
	}
}

func TestRegistering(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA)})

	ph.Token = "renewed"
	if err := h.Register(ph.RegisterRequest); err != nil {
		t.Fatal(err)
	}
	if got := h.push(t, []inbox.Item{card(cardA)}); len(got) != 0 {
		t.Errorf("a renewed token pushed a card already sent: %+v", got)
	}
	got := h.push(t, []inbox.Item{card(cardA), card(cardB)})
	if len(got) != 1 || got[0].Token != "renewed" {
		t.Errorf("pushed %+v, want one, to the renewed token", got)
	}

	if err := h.Unregister("p"); err != nil {
		t.Fatal(err)
	}
	if got := h.push(t, nil); len(got) != 0 {
		t.Errorf("a phone that unregistered was sent %+v", got)
	}
	if kept := newHarness(t, h.path).phones.list(); len(kept) != 0 {
		t.Errorf("the file keeps %+v", kept)
	}
}

func TestThePhonesFileIsTheUsersAlone(t *testing.T) {
	h := start(t, newPhone(t, "p"))
	info, err := os.Stat(h.path)
	if err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("mode %v (%v), want 0600", info.Mode(), err)
	}
	left, _ := os.ReadDir(filepath.Dir(h.path))
	if len(left) != 1 {
		t.Errorf("%d files left beside it", len(left)-1)
	}
}

// size is what Firebase counts of a message.
func size(m Message) int { return len(DataKey) + len(m.Data) }

func TestAPushFits(t *testing.T) {
	ph := newPhone(t, "p")
	long := strings.Repeat("long “text” ", 500)
	many := func(n int, change ...func(*inbox.Item)) []inbox.Item {
		its := []inbox.Item{}
		for i := range n {
			its = append(its, card(fmt.Sprintf("t%d:7:w1:card-%d", i, i), change...))
		}
		return its
	}
	longTexts := func(it *inbox.Item) {
		it.Agent.Title, it.Agent.Where, it.Ask.Text, it.Ask.Command = long, long, long, long
		it.Actions[0].Label = long
	}
	for name, items := range map[string][]inbox.Item{
		"long texts":           many(1, longTexts),
		"many long cards":      many(30, longTexts),
		"more ids than fit":    many(300),
		"a long merge command": many(1, withMerge, func(it *inbox.Item) { it.Ask.Command = long }),
	} {
		t.Run(name, func(t *testing.T) {
			h := start(t, ph)
			got := h.push(t, items)
			if len(got) != 1 || size(got[0]) > 4096 {
				t.Fatalf("%d pushes, of %d bytes", len(got), size(got[0]))
			}
			s := ph.snapshot(t, got[0].Data)
			want := []string{}
			for _, it := range items[len(items)-len(s.Cards):] {
				want = append(want, it.ID)
			}
			if !slices.Equal(cardIDs(s), want) {
				t.Errorf("the cards left out are not the oldest: %q", cardIDs(s))
			}
			if s.LeftOut != len(items)-len(s.Cards) {
				t.Errorf("%d cards are said to be left out, of %d", s.LeftOut, len(items)-len(s.Cards))
			}
			bare := true
			for _, c := range s.Cards {
				if c.Content == nil && !bare {
					t.Errorf("card %s is reduced to its id and an older one is not", c.ID)
				}
				bare = c.Content == nil
			}
			if again := h.push(t, items); len(again) != 0 {
				t.Errorf("the same list pushed again")
			}
		})
	}
}

func TestOnlyAMergeCardsCommandIsWhole(t *testing.T) {
	ph := newPhone(t, "p")
	command := "gh pr merge 5 --subject " + strings.Repeat("x", 1500)
	h := start(t, ph)
	got := h.push(t, []inbox.Item{
		card(cardA, func(it *inbox.Item) { it.Ask.Command = command }),
		card(cardB, withMerge, func(it *inbox.Item) { it.Ask.Command = command }),
		card(cardC, func(it *inbox.Item) { it.Ask.Text = command }),
	})
	s := ph.snapshot(t, got[0].Data)
	if c := s.Cards[0].Content.Command; len([]rune(c)) < minText || len(c) >= len(command) || !strings.HasSuffix(c, "…") {
		t.Errorf("another card's command = %q, want it cut", c)
	}
	if c := s.Cards[1].Content.Command; c != command {
		t.Errorf("the merge card's command = %q, want it whole", c)
	}
}

func TestTheOldestTextsAreShortenedFirst(t *testing.T) {
	ph := newPhone(t, "p")
	ask := func(n int) string { return strings.Repeat("Keep the flag?\n", n)[:n-1] + "." }
	texts := func(asks ...int) []string {
		items := []inbox.Item{}
		for i, n := range asks {
			items = append(items, card(fmt.Sprintf("t%d:7:w1:card", i), func(it *inbox.Item) { it.Ask.Text = ask(n) }))
		}
		s := ph.snapshot(t, start(t, ph).push(t, items)[0].Data)
		got := []string{}
		for _, c := range s.Cards {
			got = append(got, c.Content.Text)
		}
		return got
	}
	length := func(s string) int { return len([]rune(s)) }
	lengths := func(texts []string) []int {
		n := []int{}
		for _, s := range texts {
			n = append(n, length(s))
		}
		return n
	}

	if got := texts(900, 900); got[0] != ask(900) || got[1] != ask(900) {
		t.Errorf("asks that fit together are cut: %d characters", lengths(got))
	}
	if got := texts(1000, 1000, 1000); length(got[0]) <= minText || length(got[0]) >= 1000 || got[1] != ask(1000) || got[2] != ask(1000) {
		t.Errorf("want the oldest alone shortened, and no more than needed: %d characters", lengths(got))
	}
	if got := texts(1000, 1000, 1800); length(got[0]) != minText || length(got[1]) <= minText || length(got[1]) >= 1000 || got[2] != ask(1800) {
		t.Errorf("want the two older shortened, in turn, and the newest whole: %d characters", lengths(got))
	}
	if got := texts(1000, 1000, 5000); length(got[0]) != minText || length(got[1]) != minText || length(got[2]) < 1000 || !strings.HasPrefix(ask(5000), strings.TrimSuffix(got[2], "…")) {
		t.Errorf("want the newest shortened only as far as needed, and last: %d characters", lengths(got))
	}
}

func TestANewCardKeepsItsTextWhereverItIsListed(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	items := []inbox.Item{}
	for i := range 30 {
		items = append(items, card(fmt.Sprintf("t%d:7:w1:card", i)))
	}
	h.push(t, items)
	got := h.push(t, append([]inbox.Item{card("a:7:w1:new")}, items...))
	s := ph.snapshot(t, got[0].Data)
	if last := s.Cards[len(s.Cards)-1]; last.ID != "a:7:w1:new" || last.Content == nil || last.Content.Text != "Keep the old flag?\nIt is unused." {
		t.Errorf("the new card is %+v, want it last and whole", last)
	}
	if s.Cards[0].Content != nil {
		t.Error("the oldest card is whole, so the test is not about a push that is too long")
	}
}

func TestThePayloadShowsNothingInTheClear(t *testing.T) {
	ph, other := newPhone(t, "p"), newPhone(t, "other")
	h := start(t, ph)
	data := h.push(t, []inbox.Item{card(cardA)})[0].Data
	sealed, err := base64.StdEncoding.DecodeString(data)
	if err != nil {
		t.Fatal(err)
	}
	for _, secret := range []string{"Keep the old flag?", "orchard", machine, cardA} {
		if bytes.Contains(sealed, []byte(secret)) || strings.Contains(data, secret) {
			t.Errorf("the payload shows %q", secret)
		}
	}
	if _, err := other.open(t, sealed); err == nil {
		t.Error("another phone's key opens it")
	}
}

func TestSnapshotsFollowTheSchema(t *testing.T) {
	path, _ := filepath.Abs("../../protocol/push-snapshot.schema.json")
	schema, err := jsonschema.NewCompiler().Compile(path)
	if err != nil {
		t.Fatal(err)
	}
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA)})
	got := h.push(t, []inbox.Item{card(cardB, withMerge)}, inbox.UnreadTerminal{Address: "t1", Err: errors.New("no answer")})
	data, _ := json.Marshal(ph.snapshot(t, got[0].Data))
	v, _ := jsonschema.UnmarshalJSON(bytes.NewReader(data))
	if err := schema.Validate(v); err != nil {
		t.Errorf("%v\n%s", err, data)
	}
}
