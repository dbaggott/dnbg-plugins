package inbox

import (
	"encoding/json"
	"fmt"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"
	"testing/synctest"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/herdr"
)

// The prompt that the screen-claude-code-prompt-*.txt pages were recorded from.
var colourAndSize = []PromptQuestion{
	{
		Text:    "Which colour should the new settings page header have, given that the rest of the application is mostly grey?",
		Header:  "Colour",
		Options: []string{"Red", "A quiet green that stays readable on a dark background and in print"},
	},
	{Text: "Which size?", Header: "Size", Options: []string{"Small", "Large"}},
}

func promptLabel(t *testing.T, pid int, qs []PromptQuestion) string {
	t.Helper()
	b, err := json.Marshal(PromptLabel{Version: PromptLabelVersion, Writer: "test", Pid: pid, Questions: qs})
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

// promptOn is an agent at the prompt of qs, whose terminal shows screen.
func promptOn(t *testing.T, qs []PromptQuestion, screen string) *fakeHC {
	t.Helper()
	f := blockedOn(screen)
	f.terms["t1"].Labels[PromptLabelKey] = promptLabel(t, agentPid, qs)
	return f
}

// changed is colourAndSize after change.
func changed(change func(qs []PromptQuestion)) []PromptQuestion {
	qs := slices.Clone(colourAndSize)
	for i := range qs {
		qs[i].Options = slices.Clone(qs[i].Options)
	}
	change(qs)
	return qs
}

func TestPromptCard(t *testing.T) {
	var first Item
	for _, page := range []string{
		"first", "typing", "draft", "draft-left", "answered", "second", "submit-unanswered", "submit", "narrow-first", "narrow-submit",
	} {
		t.Run(page, func(t *testing.T) {
			its := items(t, promptOn(t, colourAndSize, readScreen(t, "screen-claude-code-prompt-"+page+".txt")))
			if len(its) != 1 {
				t.Fatalf("got %d cards, want 1", len(its))
			}
			it := its[0]
			if first.ID == "" {
				first = it
			}
			if !reflect.DeepEqual(it, first) {
				t.Errorf("card = %+v, want the one of the first page, %+v", it, first)
			}
		})
	}
	if !strings.Contains(first.ID, ":"+KindBlocked+"-") || first.Source != SourceStatus || len(first.Asks) != 2 {
		t.Fatalf("card = %+v, want a blocked one with two asks", first)
	}
	for i, q := range colourAndSize {
		if a := first.Asks[i]; a.Kind != KindBlocked || a.Text != q.Text || !slices.Equal(a.Options, q.Options) || len(a.Actions) != 0 {
			t.Errorf("ask %d = %+v, want %+v with no buttons", i, a, q)
		}
	}
	if got, want := actionIDs(first.Actions), []string{ActAnswer, ActJump}; !slices.Equal(got, want) || first.Actions[0].Input != InputChoices {
		t.Errorf("actions = %+v, want %q", first.Actions, want)
	}
	other := changed(func(qs []PromptQuestion) { qs[1].Options[0] = "Tiny" })
	screen := strings.ReplaceAll(readScreen(t, "screen-claude-code-prompt-second.txt"), "Small", "Tiny")
	if its := items(t, promptOn(t, other, screen)); its[0].ID == first.ID {
		t.Error("another prompt has the same card")
	}
}

// A terminal so narrow that the line of tabs wraps too, with questions in
// markdown, which Claude Code draws as it is.
func TestPromptCardWithWrappedTabs(t *testing.T) {
	qs := []PromptQuestion{
		{Text: "Use `go test ./...` or **bold**?\n\nSecond paragraph with a_b_c and 1. a number.", Header: "First long h", Options: []string{"`code` option", "**Bold** option"}},
		{Text: "Two?", Header: "Second one x", Options: []string{"A", "B"}},
		{Text: "Three?", Header: "Third header", Options: []string{"A", "B"}},
		{Text: "Four?", Header: "Fourth heads", Options: []string{"C", "D"}},
	}
	for _, page := range []string{"narrow-tabs", "narrow-tabs-submit"} {
		its := items(t, promptOn(t, qs, readScreen(t, "screen-claude-code-prompt-"+page+".txt")))
		if len(its[0].Asks) != 4 {
			t.Errorf("%s: asks = %+v, want 4", page, its[0].Asks)
		}
	}
}

// Claude Code before 2.1.345 draws other tabs, and a "Chat about this".
func TestPromptCardOnAnOlderClaudeCode(t *testing.T) {
	qs := []PromptQuestion{
		{Text: "Which color?", Header: "Color", Options: []string{"Red", "Green"}},
		{Text: "Which toppings?", Header: "Toppings", Options: []string{"Nuts", "Sprinkles", "Cream"}},
	}
	its := items(t, promptOn(t, qs, readScreen(t, "screen-claude-code-form-first.txt")))
	if len(its[0].Asks) != 2 {
		t.Errorf("asks = %+v, want 2", its[0].Asks)
	}
}

// In each of these the card is the one the screen alone makes.
func TestPromptCardFromTheScreen(t *testing.T) {
	screen := readScreen(t, "screen-claude-code-prompt-first.txt")
	want := items(t, blockedOn(screen))[0]
	if len(want.Asks) != 1 || len(want.Asks[0].Actions) != 3 {
		t.Fatalf("the screen's own card = %+v, want one ask with its options as buttons", want)
	}
	labels := map[string]string{
		"not valid":      "{",
		"another pid":    promptLabel(t, agentPid+1, colourAndSize),
		"one question":   promptLabel(t, agentPid, colourAndSize[:1]),
		"same questions": promptLabel(t, agentPid, changed(func(qs []PromptQuestion) { qs[1] = qs[0] })),
	}
	changes := map[string]func(qs []PromptQuestion){
		"an earlier prompt, by its text":    func(qs []PromptQuestion) { qs[0].Text = "Which colour?" },
		"an earlier prompt, by its options": func(qs []PromptQuestion) { qs[0].Options[1] = "Blue" },
		"an earlier prompt, by its length":  func(qs []PromptQuestion) { qs[0].Options = qs[0].Options[:1] },
		"an earlier prompt, by its headers": func(qs []PromptQuestion) { qs[1].Header = "Weight" },
		"several answers":                   func(qs []PromptQuestion) { qs[0].MultiSelect = true },
		"several answers, later":            func(qs []PromptQuestion) { qs[1].MultiSelect = true },
		"a preview":                         func(qs []PromptQuestion) { qs[0].Preview = true },
		"a preview, later":                  func(qs []PromptQuestion) { qs[1].Preview = true },
	}
	for name, change := range changes {
		labels[name] = promptLabel(t, agentPid, changed(change))
	}
	for name, label := range labels {
		t.Run(name, func(t *testing.T) {
			f := blockedOn(screen)
			f.terms["t1"].Labels[PromptLabelKey] = label
			if got := items(t, f)[0]; !reflect.DeepEqual(got, want) {
				t.Errorf("card = %+v, want %+v", got, want)
			}
		})
	}
	t.Run("a permission prompt", func(t *testing.T) {
		f := promptOn(t, colourAndSize, readScreen(t, "screen-claude-code-permission.txt"))
		if got := items(t, f)[0]; len(got.Asks) != 1 || got.prompt != nil {
			t.Errorf("card = %+v, want the screen's", got)
		}
	})
}

// formModel is Claude Code's prompt, as it was seen to take keys on 2.1.345.
// TestFormModel holds what it draws to the recorded pages.
type formModel struct {
	qs []PromptQuestion
	// at is the page, len(qs) the submit page, and gone is after it.
	at, cursor int
	gone       bool
	// choice is each question's answered option, the typed one's included, or
	// 0, and drafts what each text box holds.
	choice []int
	drafts []string
	// stuck is a key that does nothing.
	stuck string
}

func newForm(qs []PromptQuestion) *formModel {
	return &formModel{qs: qs, cursor: 1, choice: make([]int, len(qs)), drafts: make([]string, len(qs))}
}

func (m *formModel) typed() int { return len(m.qs[m.at].Options) + 1 }

func (m *formModel) open(at int) {
	m.at, m.cursor = at, 1
	if at < len(m.qs) && m.choice[at] > 0 && m.choice[at] < m.typed() {
		m.cursor = m.choice[at]
	}
}

func (m *formModel) take(cmd, input string) string {
	switch {
	case m.gone || input == m.stuck:
	case cmd == "send":
		if m.at < len(m.qs) && m.cursor == m.typed() {
			m.drafts[m.at] += input
			m.choice[m.at] = m.typed()
			m.open(m.at + 1)
		}
	default:
		m.key(input)
	}
	return m.draw()
}

func (m *formModel) key(key string) {
	n, err := strconv.Atoi(key)
	if m.at == len(m.qs) {
		switch {
		case key == "left":
			m.open(m.at - 1)
		case err == nil && n <= 2:
			m.gone = true
		}
		return
	}
	inBox := m.cursor == m.typed()
	draft := &m.drafts[m.at]
	switch {
	case key == "up":
		m.cursor = max(1, m.cursor-1)
	case key == "down":
		m.cursor = min(m.typed(), m.cursor+1)
	case inBox && key == "ctrl+u":
		// It takes a line's text, then the line break before it.
		if i := strings.LastIndex(*draft, "\n"); i == len(*draft)-1 && i >= 0 {
			*draft = (*draft)[:i]
		} else {
			*draft = (*draft)[:i+1]
		}
		if *draft == "" && m.choice[m.at] == m.typed() {
			m.choice[m.at] = 0
		}
	case inBox && err == nil:
		*draft += key
	case inBox:
	case key == "left":
		m.open(max(0, m.at-1))
	case err == nil && n < m.typed(), err == nil && n == m.typed() && *draft != "":
		m.choice[m.at] = n
		m.open(m.at + 1)
	case err == nil && n == m.typed():
		m.cursor = n
	}
}

// answers are what the agent gets: each question's option or text, and its note.
func (m *formModel) answers() []string {
	var out []string
	for i, q := range m.qs {
		switch c := m.choice[i]; {
		case c == 0:
			out = append(out, "")
		case c <= len(q.Options) && m.drafts[i] != "":
			out = append(out, q.Options[c-1]+" note: "+m.drafts[i])
		case c <= len(q.Options):
			out = append(out, q.Options[c-1])
		default:
			out = append(out, m.drafts[i])
		}
	}
	return out
}

func (m *formModel) draw() string {
	if m.gone {
		return "────\n❯ \n────\n"
	}
	var b strings.Builder
	b.WriteString(strings.Repeat("─", 200) + "\n  Ask ")
	mark := func(on bool) string {
		if on {
			return " ✔"
		}
		return ""
	}
	for i, q := range m.qs {
		b.WriteString(" " + q.Header + mark(m.choice[i] > 0) + "  ")
	}
	b.WriteString(" Submit\n\n")
	line := func(n int, label string) {
		cursor := "  "
		if n == m.cursor {
			cursor = "❯ "
		}
		fmt.Fprintf(&b, "  %s%d. %s\n", cursor, n, label)
	}
	if m.at == len(m.qs) {
		for i, q := range m.qs {
			answer := m.answers()[i]
			if answer == "" {
				answer = "Not answered"
			}
			b.WriteString("  " + q.Header + ":  " + answer + "\n")
		}
		b.WriteString("\n")
		line(1, "Submit answers")
		line(2, "Cancel")
	} else {
		q := m.qs[m.at]
		b.WriteString("  " + q.Text + "\n")
		for i, o := range q.Options {
			line(i+1, o+mark(m.choice[m.at] == i+1))
			b.WriteString("       description\n")
		}
		draft := m.drafts[m.at]
		if draft == "" {
			draft = "Type something else"
		}
		own, rest, more := strings.Cut(draft, "\n")
		line(m.typed(), own+mark(m.choice[m.at] == m.typed()))
		if more {
			b.WriteString("       " + strings.ReplaceAll(rest, "\n", "\n       ") + "\n")
		}
	}
	footer := "enter to select"
	if m.at < len(m.qs) && m.cursor == m.typed() {
		footer = "enter to submit"
	}
	b.WriteString("\n  ↑/↓ to navigate · " + footer + " · esc to cancel\n")
	return b.String()
}

// after is the prompt after inputs, each a key, or "type:" and what is typed
// into the page's box.
func (m *formModel) after(inputs ...string) *formModel {
	for _, in := range inputs {
		if text, ok := strings.CutPrefix(in, "type:"); ok {
			m.drafts[m.at] = text
			m.cursor = m.typed()
		} else {
			m.key(in)
		}
	}
	return m
}

// The model draws, after the same keys, the page that was recorded.
func TestFormModel(t *testing.T) {
	cases := []struct {
		page string
		keys []string
	}{
		{"first", nil},
		{"typing", []string{"3"}},
		{"draft", []string{"type:teal"}},
		{"draft-left", []string{"type:teal", "up"}},
		{"second", []string{"1"}},
		{"answered", []string{"type:teal", "up", "1", "2", "left", "left"}},
		{"submit", []string{"type:teal", "up", "1", "2"}},
	}
	for _, c := range cases {
		t.Run(c.page, func(t *testing.T) {
			m := newForm(colourAndSize).after(c.keys...)
			got, ok := readPage(m.draw(), colourAndSize)
			want, recorded := readPage(readScreen(t, "screen-claude-code-prompt-"+c.page+".txt"), colourAndSize)
			if !ok || !recorded {
				t.Fatalf("read the model's page: %v, the recorded one: %v", ok, recorded)
			}
			got.question, got.drawn, want.question, want.drawn = nil, nil, nil, nil
			if !reflect.DeepEqual(got, want) {
				t.Errorf("the model draws %+v, and Claude Code %+v", got, want)
			}
		})
	}
}

// answerPrompt presses Answer on t1's card with an answer for each ask, an
// option of the ask by its name and anything else as a text.
func answerPrompt(t *testing.T, f *fakeHC, answers ...string) ActResult {
	t.Helper()
	it := items(t, f)[0]
	p := Press{ItemID: it.ID, ActionID: ActAnswer}
	for i, a := range answers {
		answer := Answer{Ask: it.Asks[i].Key}
		if slices.Contains(it.Asks[i].Options, a) {
			answer.Option = a
		} else {
			answer.Text = a
		}
		p.Answers = append(p.Answers, answer)
	}
	return f.inbox().Act(t.Context(), p)
}

func TestAnswerPrompt(t *testing.T) {
	starts := map[string][]string{
		"the first page":                         nil,
		"a later page with the first answered":   {"1"},
		"a later page with the first typed":      {"type:teal", "up", "3"},
		"a box open":                             {"3"},
		"a box open with a draft":                {"type:teal"},
		"a box open with a draft of three lines": {"type:teal\n\nor so"},
		"a later page's box open with a draft":   {"1", "type:huge"},
		"a draft left in a box":                  {"type:teal", "up"},
		"the submit page":                        {"1", "2"},
		"the submit page, with a note":           {"type:teal", "up", "1", "2"},
	}
	for name, keys := range starts {
		for _, want := range [][]string{{"Red", "Large"}, {"crimson,\nalmost", "Small"}, {"Red", "2 metres"}} {
			t.Run(name+", "+want[0]+", "+want[1], func(t *testing.T) {
				m := newForm(colourAndSize).after(keys...)
				f := promptOn(t, colourAndSize, m.draw())
				f.react = m.take
				if res := answerPrompt(t, f, want...); res.Result != ResultOK {
					t.Fatalf("press = %+v", res)
				}
				if !m.gone || !slices.Equal(m.answers(), want) {
					t.Errorf("submitted %v with %q, want %q; wrote %q", m.gone, m.answers(), want, f.writes())
				}
			})
		}
	}
}

func TestAnswerPromptRefused(t *testing.T) {
	f := promptOn(t, colourAndSize, newForm(colourAndSize).draw())
	it := items(t, f)[0]
	first, second := it.Asks[0].Key, it.Asks[1].Key
	cases := map[string]struct {
		answers []Answer
		err     string
	}{
		"none":                 {nil, "question 1 has no answer"},
		"one missing":          {[]Answer{{Ask: first, Option: "Red"}}, "question 2 has no answer"},
		"one blank":            {[]Answer{{Ask: first, Text: " \n"}, {Ask: second, Option: "Small"}}, "question 1 has no answer"},
		"an option and a text": {[]Answer{{Ask: first, Option: "Red", Text: "ish"}, {Ask: second, Option: "Small"}}, "both"},
		"two to one question":  {[]Answer{{Ask: first, Option: "Red"}, {Ask: first, Text: "ish"}, {Ask: second, Option: "Small"}}, "two answers"},
		"an option it has not": {[]Answer{{Ask: first, Option: "Blue"}, {Ask: second, Option: "Small"}}, "no option"},
		"another's option":     {[]Answer{{Ask: first, Option: "Small"}, {Ask: second, Option: "Small"}}, "no option"},
		"an ask that is stale": {[]Answer{{Ask: "gone", Option: "Red"}, {Ask: second, Option: "Small"}}, ""},
	}
	for name, c := range cases {
		t.Run(name, func(t *testing.T) {
			res := f.inbox().Act(t.Context(), Press{ItemID: it.ID, ActionID: ActAnswer, Answers: c.answers, Text: "Red"})
			if c.err == "" && res.Result != ResultStale || c.err != "" && (res.Result != ResultError || !strings.Contains(res.Message, c.err)) {
				t.Errorf("press = %+v, want %q", res, c.err)
			}
		})
	}
	if w := f.writes(); len(w) != 0 {
		t.Errorf("writes = %q, want none", w)
	}
}

func TestAnswerPromptStops(t *testing.T) {
	prompt := newForm(colourAndSize).draw()
	another := strings.Replace(prompt, "Which colour", "What colour", 1)
	const none = "Answered: none. Not answered: 1 ("
	const one = "Answered: 1 ("
	cases := []struct {
		name string
		// screen is what the terminal shows once the card is listed and the
		// press has found it, and stuck a key that does nothing.
		screen, stuck string
		start         []string
		writes        [][]string
		err           string
	}{
		{"another page before any key", another, "", nil, nil, none},
		{"no longer at the prompt", answered, "", nil, nil, none},
		{"going back does not redraw", "", "left", []string{"1"}, [][]string{keyPress("left")}, none},
		{"the first answer does not redraw", "", "1", nil, [][]string{keyPress("1")}, none},
		{"the second answer does not redraw", "", "2", nil, [][]string{keyPress("1"), keyPress("2")}, one},
		{"the box does not empty", "", "ctrl+u", []string{"type:teal"}, [][]string{keyPress("ctrl+u")}, none},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			synctest.Test(t, func(t *testing.T) {
				m := newForm(colourAndSize).after(c.start...)
				m.stuck = c.stuck
				f := promptOn(t, colourAndSize, m.draw())
				f.react = m.take
				if c.screen != "" {
					f.afterReads = map[int]string{2: c.screen}
				}
				res := answerPrompt(t, f, "Red", "Large")
				if res.Result != ResultError || !strings.Contains(res.Message, "not submitted") || !strings.Contains(res.Message, c.err) {
					t.Errorf("press = %+v, want an error with %q", res, c.err)
				}
				if got := f.writes(); !reflect.DeepEqual(got, c.writes) {
					t.Errorf("writes = %q, want %q", got, c.writes)
				}
			})
		})
	}
	t.Run("the prompt does not go", func(t *testing.T) {
		synctest.Test(t, func(t *testing.T) {
			f := promptOn(t, colourAndSize, prompt)
			m := newForm(colourAndSize)
			f.react = func(cmd, input string) string {
				if m.at == 2 {
					return m.draw()
				}
				return m.take(cmd, input)
			}
			res := answerPrompt(t, f, "Red", "Large")
			if res.Result != ResultError || !strings.Contains(res.Message, "Not answered: none. ") {
				t.Errorf("press = %+v, want an error that says both were answered", res)
			}
		})
	})
}

// After a Send that stopped halfway, the card is still there and another starts
// again from the first question.
func TestAnswerPromptAgain(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		m := newForm(colourAndSize)
		m.stuck = "2"
		f := promptOn(t, colourAndSize, m.draw())
		f.react = m.take
		if res := answerPrompt(t, f, "Red", "Large"); res.Result != ResultError {
			t.Fatalf("first press = %+v, want an error", res)
		}
		m.stuck = ""
		if res := answerPrompt(t, f, "crimson", "Large"); res.Result != ResultOK || !slices.Equal(m.answers(), []string{"crimson", "Large"}) {
			t.Errorf("second press = %+v, answers %q", res, m.answers())
		}
	})
}

func TestPromptIsClaudeCodes(t *testing.T) {
	f := promptOn(t, colourAndSize, readScreen(t, "screen-claude-code-prompt-first.txt"))
	f.terms["t1"].Status = &herdr.Status{App: "codex", State: StateBlocked}
	if it := items(t, f)[0]; it.prompt != nil {
		t.Errorf("card = %+v, want none of the label's questions", it)
	}
}
