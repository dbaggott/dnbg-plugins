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
	"sync"
	"testing"
	"time"
	"unicode/utf8"

	"github.com/santhosh-tekuri/jsonschema/v6"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

const machine = "enoki.tail1234.ts.net"

// fakeFirebase keeps the messages it was handed. It fails each with err, when
// that is set, and with refuse's answer for it.
type fakeFirebase struct {
	mu     sync.Mutex
	got    []Message
	err    error
	refuse func(m Message) error
}

func (f *fakeFirebase) Send(_ context.Context, m Message) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.err != nil {
		return f.err
	}
	if f.refuse != nil {
		if err := f.refuse(m); err != nil {
			return err
		}
	}
	f.got = append(f.got, m)
	return nil
}

// take returns the messages handed since the last take.
func (f *fakeFirebase) take() []Message {
	got := f.got
	f.got = nil
	return got
}

type harness struct {
	*Pusher
	fcm   *fakeFirebase
	path  string
	clock *time.Time
}

// newHarness is a server start on the phones kept in path.
func newHarness(t *testing.T, path string) harness {
	t.Helper()
	phones, err := OpenPhones(path)
	if err != nil {
		t.Fatal(err)
	}
	fcm := &fakeFirebase{}
	clock := time.UnixMilli(1_800_000_000_000)
	return harness{NewPusher(phones, fcm, machine, func() time.Time { return clock }, slog.New(slog.DiscardHandler)), fcm, path, &clock}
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

// push gives the pusher a list at the next revision, with what it could not
// read, sends what it calls for, and returns that.
func (h harness) push(t *testing.T, items []inbox.Item, unread ...string) []Message {
	t.Helper()
	revision, err := h.NextRevision()
	if err != nil {
		t.Fatal(err)
	}
	h.Listed(inbox.ItemList{Version: inbox.ProtocolVersion, Items: items, Revision: revision, Unread: unread})
	if err := h.sync(t.Context()); err != nil && h.fcm.err == nil && h.fcm.refuse == nil {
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

// told says what messages tell ph, sorted: each card as its id, with its
// Merge, and the cards gone, each message ending in ! when it is high priority.
func told(t *testing.T, ph testPhone, messages []Message) []string {
	t.Helper()
	all := []string{}
	for _, m := range messages {
		p := ph.push(t, m.Data)
		what := "gone " + strings.Join(p.Gone, " ")
		if p.Card != nil {
			what = p.Card.ID
			if slices.ContainsFunc(p.Card.Buttons, func(b inbox.Button) bool { return b.ID == inbox.ActMerge }) {
				what += " with Merge"
			}
		}
		if m.High {
			what += "!"
		}
		if m.Token != ph.Token || p.Machine != machine || p.Revision == 0 {
			t.Errorf("a push to %q of machine %q, revision %d", m.Token, p.Machine, p.Revision)
		}
		all = append(all, what)
	}
	slices.Sort(all)
	return all
}

func wantTold(t *testing.T, name string, ph testPhone, got []Message, want ...string) {
	t.Helper()
	if told := told(t, ph, got); !slices.Equal(told, want) {
		t.Errorf("%s: pushed %q, want %q", name, told, want)
	}
}

const (
	cardA = "t1:7:w1:a"
	cardB = "t2:7:w1:b"
	cardC = "t3:7:w1:c"
)

func TestPushesEachDifference(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	checks := func(value string) func(*inbox.Item) {
		return func(it *inbox.Item) {
			it.Subject = &inbox.Subject{URL: "https://github.com/o/r/pull/5", Facts: []inbox.Fact{{Name: "checks", Value: value}}}
		}
	}
	for _, step := range []struct {
		name  string
		items []inbox.Item
		want  []string
	}{
		{"nothing yet", nil, nil},
		{"a card arrives", []inbox.Item{card(cardA, checks("1 pending"))}, []string{cardA + "!"}},
		{"a fact changes", []inbox.Item{card(cardA, checks("1 passing"))}, nil},
		{"its buttons change", []inbox.Item{card(cardA, checks("1 passing"), withMerge)}, []string{cardA + " with Merge"}},
		{"two arrive", []inbox.Item{card(cardC), card(cardB), card(cardA, withMerge)}, []string{cardB + "!", cardC + "!"}},
		{"the same cards in another order", []inbox.Item{card(cardA, withMerge), card(cardB), card(cardC)}, nil},
		{"two go as one loses Merge", []inbox.Item{card(cardA)}, []string{"gone " + cardB + " " + cardC, cardA}},
		{"one goes as another arrives", []inbox.Item{card(cardB)}, []string{"gone " + cardA, cardB + "!"}},
		{"the last goes", nil, []string{"gone " + cardB}},
		{"still nothing", nil, nil},
	} {
		want := slices.Sorted(slices.Values(step.want))
		wantTold(t, step.name, ph, h.push(t, step.items), want...)
	}
}

func TestAFailedSendIsTriedAgainAndHoldsUpNoOther(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	both := []inbox.Item{card(cardA), card(cardB)}
	h.fcm.refuse = func(m Message) error {
		if p := ph.push(t, m.Data); p.Card != nil && p.Card.ID == cardA {
			return errors.New("no network")
		}
		return nil
	}
	wantTold(t, "while one fails", ph, h.push(t, both), cardB+"!")
	wantTold(t, "while it still fails", ph, h.push(t, both))
	h.fcm.refuse = nil
	wantTold(t, "after the failure", ph, h.push(t, both), cardA+"!")
	wantTold(t, "after it succeeded", ph, h.push(t, both))

	h.fcm.err = errors.New("no network")
	h.push(t, []inbox.Item{card(cardA, withMerge)})
	h.fcm.err = nil
	wantTold(t, "a change and a removal that failed", ph, h.push(t, []inbox.Item{card(cardA, withMerge)}), "gone "+cardB, cardA+" with Merge")
}

// Firebase can take a push whose answer is lost, so the phone may have what
// the server does not know to have arrived.
func TestWhatASendWithoutAnAnswerMayHaveBroughtIsCorrected(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.fcm.err = errors.New("the answer was lost")
	h.push(t, []inbox.Item{card(cardA)})
	restarted := newHarness(t, h.path)
	wantTold(t, "a card that went", ph, restarted.push(t, nil), "gone "+cardA)
	wantTold(t, "once its removal is sent", ph, restarted.push(t, nil))

	restarted.push(t, []inbox.Item{card(cardB)})
	restarted.fcm.err = h.fcm.err
	restarted.push(t, []inbox.Item{card(cardB, withMerge)})
	restarted.fcm.err = nil
	wantTold(t, "a card that has its earlier buttons again", ph, restarted.push(t, []inbox.Item{card(cardB)}), cardB)
}

func TestAnUnregisteredPhoneIsDropped(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.fcm.err = ErrUnregistered
	h.push(t, []inbox.Item{card(cardA), card(cardB)})
	h.fcm.err = nil
	wantTold(t, "a dropped phone", ph, h.push(t, []inbox.Item{card(cardC)}))
	if kept := newHarness(t, h.path).phones.list(); len(kept) != 0 {
		t.Errorf("the file keeps %+v", kept)
	}
}

func TestARestartSendsOnlyWhatChangedMeanwhile(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA), card(cardB)})
	wantTold(t, "nothing changed", ph, newHarness(t, h.path).push(t, []inbox.Item{card(cardA), card(cardB)}))
	wantTold(t, "one went and one arrived", ph, newHarness(t, h.path).push(t, []inbox.Item{card(cardB), card(cardC)}), "gone "+cardA, cardC+"!")
}

func TestRevisionsOnlyGrow(t *testing.T) {
	path := filepath.Join(t.TempDir(), "phones.json")
	last := int64(0)
	next := func(name string, h harness) {
		t.Helper()
		got, err := h.NextRevision()
		if err != nil || got <= last {
			t.Errorf("%s: revision %d after %d (%v)", name, got, last, err)
		}
		last = got
	}
	h := newHarness(t, path)
	next("the first", h)
	next("within the same millisecond", h)
	*h.clock = h.clock.Add(-time.Hour)
	next("with the clock set back", h)
	h = newHarness(t, path)
	*h.clock = h.clock.Add(-time.Hour)
	next("after a restart with the clock set back", h)
	if err := os.Remove(path); err != nil {
		t.Fatal(err)
	}
	h = newHarness(t, path)
	*h.clock = h.clock.Add(time.Second)
	next("with the file lost", h)
}

func TestAnUnreadTerminalKeepsItsCards(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA), card(cardB)})
	wantTold(t, "a failed read", ph, h.push(t, []inbox.Item{card(cardB)}, "t1"))
	// Its blocked card without the picker that the screen would show.
	wantTold(t, "a failed read of the screen", ph, h.push(t, []inbox.Item{card("t1:7:w1:blocked-1"), card(cardB)}, "t1"))
	wantTold(t, "another terminal's card", ph, h.push(t, []inbox.Item{card(cardB), card(cardC)}, "t1"), cardC+"!")
	wantTold(t, "the terminal read again", ph, h.push(t, []inbox.Item{card(cardA), card(cardB), card(cardC)}))
}

func TestABlockedAgentWhoseScreenCannotBeReadIsSent(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.fcm.err = errors.New("no network")
	h.push(t, []inbox.Item{card(cardA)}, "t1")
	h.fcm.err = nil
	wantTold(t, "after a failed send", ph, h.push(t, []inbox.Item{card(cardA)}, "t1"), cardA+"!")
	wantTold(t, "once sent", ph, h.push(t, []inbox.Item{card(cardA)}, "t1"))
}

func TestAFailedReadOfGitHubKeepsMerge(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA, withMerge)})
	wantTold(t, "GitHub could not be read", ph, h.push(t, []inbox.Item{card(cardA)}, cardA))
	wantTold(t, "nor for a new card", ph, h.push(t, []inbox.Item{card(cardA), card(cardB)}, cardA, cardB), cardB+"!")
	wantTold(t, "a pull request that can't be merged any more", ph, h.push(t, []inbox.Item{card(cardA), card(cardB)}), cardA)
}

func TestRegistering(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	h.push(t, []inbox.Item{card(cardA)})

	ph.Token = "renewed"
	if err := h.Register(ph.RegisterRequest); err != nil {
		t.Fatal(err)
	}
	wantTold(t, "a renewed token", ph, h.push(t, []inbox.Item{card(cardA), card(cardB)}), cardB+"!")

	if err := h.Unregister("p"); err != nil {
		t.Fatal(err)
	}
	wantTold(t, "a phone that unregistered", ph, h.push(t, nil))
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
	mergeCommand := "gh pr merge 5 --subject " + strings.Repeat("x", 900)
	ask := strings.Repeat("Keep the old flag?\n", 53) + "Or drop it?"
	for name, c := range map[string]struct {
		change func(*inbox.Item)
		check  func(c inbox.PushCard) bool
	}{
		"an ask and a command within the limit are whole": {
			func(it *inbox.Item) { it.Ask.Text, it.Ask.Command = ask, mergeCommand },
			func(c inbox.PushCard) bool { return c.Text == ask && c.Command == mergeCommand && len(c.Buttons) == 2 },
		},
		"long texts are cut": {
			func(it *inbox.Item) {
				long := strings.Repeat("long text ", 500)
				it.Agent.Title, it.Agent.Where, it.Ask.Text, it.Ask.Command, it.Actions[0].Label = long, long, long, long, long
			},
			func(c inbox.PushCard) bool {
				length := utf8.RuneCountInString
				return length(c.Title) == 40 && length(c.Where) == 40 && length(c.Buttons[0].Label) == 40 &&
					length(c.Text) == 1024 && length(c.Command) == 1024 && strings.HasSuffix(c.Text, "…")
			},
		},
		"a long ask in a three-byte script is cut further": {
			func(it *inbox.Item) {
				withMerge(it)
				it.Ask.Text = strings.Repeat("旗", 1500)
			},
			func(c inbox.PushCard) bool {
				n := utf8.RuneCountInString(c.Text)
				return n > 800 && n < 1024 && c.Command == "gh pr merge 5" && len(c.Buttons) == 3
			},
		},
		"a merge command longer than the limit goes, and Merge with it": {
			func(it *inbox.Item) { withMerge(it); it.Ask.Command = strings.Repeat("x", 1025) },
			func(c inbox.PushCard) bool { return c.Text == "Merge it" && c.Command == "" && len(c.Buttons) == 2 },
		},
		"buttons that do not fit go": {
			func(it *inbox.Item) {
				for i := range 100 {
					it.Actions = append(it.Actions, inbox.Action{ID: fmt.Sprintf("option-%d-ecd9ce7a", i), Label: "An option", Kind: inbox.ActionEffect, Scope: inbox.ScopeItem})
				}
			},
			func(c inbox.PushCard) bool {
				return c.Text == "Keep the old flag?\nIt is unused." && len(c.Buttons) == 0
			},
		},
	} {
		t.Run(name, func(t *testing.T) {
			h := start(t, ph)
			items := []inbox.Item{card(cardA, c.change)}
			got := h.push(t, items)
			if len(got) != 1 || size(got[0]) > 4096 {
				t.Fatalf("%d pushes, %d bytes", len(got), size(got[0]))
			}
			if p := ph.push(t, got[0].Data); !c.check(*p.Card) {
				t.Errorf("pushed %+v", *p.Card)
			}
			wantTold(t, "the same list", ph, h.push(t, items))
		})
	}
}

func TestMoreGoneThanFitInOnePush(t *testing.T) {
	ph := newPhone(t, "p")
	h := start(t, ph)
	items, want := []inbox.Item{}, []string{}
	for i := range 300 {
		id := fmt.Sprintf("t%03d:7:w1:card-%d", i, i)
		items, want = append(items, card(id)), append(want, id)
	}
	h.push(t, items)
	got, gone := h.push(t, nil), []string{}
	for _, m := range got {
		if size(m) > 4096 || m.High {
			t.Errorf("a push of %d bytes, high %v", size(m), m.High)
		}
		gone = append(gone, ph.push(t, m.Data).Gone...)
	}
	slices.Sort(gone)
	if len(got) < 2 || !slices.Equal(gone, want) {
		t.Errorf("%d pushes name %d cards, want each of %d once", len(got), len(gone), len(want))
	}
	wantTold(t, "afterwards", ph, h.push(t, nil))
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

func TestPushesFollowTheSchema(t *testing.T) {
	path, _ := filepath.Abs("../../protocol/push.schema.json")
	schema, err := jsonschema.NewCompiler().Compile(path)
	if err != nil {
		t.Fatal(err)
	}
	ph := newPhone(t, "p")
	h := start(t, ph)
	for _, m := range append(h.push(t, []inbox.Item{card(cardA, withMerge)}), h.push(t, nil)...) {
		data, _ := json.Marshal(ph.push(t, m.Data))
		v, _ := jsonschema.UnmarshalJSON(bytes.NewReader(data))
		if err := schema.Validate(v); err != nil {
			t.Errorf("%v\n%s", err, data)
		}
	}
}
