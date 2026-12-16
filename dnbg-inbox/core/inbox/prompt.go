package inbox

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"unicode"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/herdr"
)

// PromptLabelKey is the terminal label a workflow writes the questions of a
// prompt to, just before the agent's harness shows it. Nothing clears it.
const PromptLabelKey = "inbox.prompt"

// ParsePromptLabel decodes and validates an `inbox.prompt` value against
// protocol/prompt-label.schema.json; the tests hold the two to the same cases.
func ParsePromptLabel(value string) (PromptLabel, error) {
	// Nil tells a missing field.
	var wire struct {
		Version   json.RawMessage `json:"version"`
		Writer    string          `json:"writer"`
		Pid       json.RawMessage `json:"pid"`
		Questions []struct {
			Text        string    `json:"text"`
			Header      *string   `json:"header"`
			Options     []*string `json:"options"`
			MultiSelect *bool     `json:"multiSelect"`
			Preview     *bool     `json:"preview"`
		} `json:"questions"`
	}
	var l PromptLabel
	if err := decodeLabel(value, &wire); err != nil {
		return l, err
	}
	pid, err := writtenFor(PromptLabelVersion, wire.Version, wire.Pid)
	if err != nil {
		return l, err
	}
	if wire.Writer == "" {
		return l, errors.New("writer is empty")
	}
	if len(wire.Questions) == 0 {
		return l, errors.New("questions is missing or empty")
	}
	l = PromptLabel{Version: PromptLabelVersion, Writer: wire.Writer, Pid: pid}
	for i, w := range wire.Questions {
		if w.Text == "" || w.Header == nil || w.Options == nil || w.MultiSelect == nil || w.Preview == nil {
			return l, fmt.Errorf("questions[%d]: text, header, options, multiSelect or preview is missing", i)
		}
		q := PromptQuestion{Text: w.Text, Header: *w.Header, Options: []string{}, MultiSelect: *w.MultiSelect, Preview: *w.Preview}
		for _, o := range w.Options {
			if o == nil || *o == "" {
				return l, fmt.Errorf("questions[%d]: an option is empty", i)
			}
			q.Options = append(q.Options, *o)
		}
		l.Questions = append(l.Questions, q)
	}
	return l, nil
}

// promptQuestions returns the questions in t's `inbox.prompt` label when one
// Send can answer them all: Claude Code's, written for t's agent, two or more
// that differ in their text, none taking several answers or showing previews.
// It is nil otherwise. Whether the prompt is the one on the screen is readPage's
// to say.
func promptQuestions(t herdr.Terminal) []PromptQuestion {
	if t.Status.App != "claude-code" {
		return nil
	}
	l, err := ParsePromptLabel(t.Labels[PromptLabelKey])
	if err != nil || l.Pid != t.Pid() || len(l.Questions) < 2 {
		return nil
	}
	texts := map[string]bool{}
	for _, q := range l.Questions {
		if q.MultiSelect || q.Preview || texts[squash(q.Text)] {
			return nil
		}
		texts[squash(q.Text)] = true
	}
	return l.Questions
}

// promptCard is the card of a whole prompt, with an ask for each question. It
// is the same card on every page of the prompt, however far that is filled in.
func promptCard(qs []PromptQuestion) card {
	c := card{source: SourceStatus, prompt: qs}
	var all []string
	for _, q := range qs {
		key := digest(append([]string{q.Header, q.Text}, q.Options...)...)
		all = append(all, key)
		c.asks = append(c.asks, Ask{Key: key, Kind: KindBlocked, Text: q.Text, Options: q.Options})
	}
	c.key = KindBlocked + "-" + digest(all...)
	return c
}

// promptPage is the page of a prompt that a screen shows.
type promptPage struct {
	// at is the index of the page's question, or the number of questions on
	// the page that submits the prompt.
	at int
	drawnPicker
}

// box is what the page draws of its typed option, which changes with the
// draft in it.
func (p promptPage) box() string { return strings.Join(p.drawn[p.typed-1], "\n") }

// readPage returns the page of the prompt with questions qs that screen shows,
// or false when it shows none. White space counts nowhere, since a narrow
// terminal wraps what it draws.
func readPage(screen string, qs []PromptQuestion) (promptPage, bool) {
	if d, ok := claudeCodePicker.scan(screen); !ok {
		return promptPage{}, false
	} else if isSubmitPage(d, qs) {
		return promptPage{len(qs), d}, true
	}
	tabs := squashTabs("Ask")
	for _, q := range qs {
		tabs += squashTabs(q.Header)
	}
	tabs += squashTabs("Submit")
	for i, q := range qs {
		d, ok := promptPicker(len(q.Options)).scan(screen)
		if !ok || d.typed == 0 || !drawsOptions(d, q.Options) {
			continue
		}
		above, ok := strings.CutSuffix(squash(strings.Join(d.question, "")), squash(q.Text))
		// Claude Code before 2.1.345 draws no "Ask".
		above = squashTabs(above)
		if ok && (above == tabs || "Ask"+above == tabs) {
			return promptPage{i, d}, true
		}
	}
	return promptPage{}, false
}

// promptPicker is claudeCodePicker for a question known to have n options
// before the typed one, so that it needs no footer to tell the typed one, which
// a very narrow terminal cuts short.
func promptPicker(n int) pickerLayout {
	l := claudeCodePicker
	l.typed = func(labels []string, _ string) int {
		if len(labels) == n+1 || len(labels) == n+2 && claudeCodeLeaves(labels[n+1]) {
			return n + 1
		}
		return 0
	}
	return l
}

// drawsOptions reports whether d's first options are options. A label is only
// the start of what is drawn, since its description and the mark of an answered
// option follow it.
func drawsOptions(d drawnPicker, options []string) bool {
	for i, o := range options {
		if !strings.HasPrefix(squash(d.labels[i]+strings.Join(d.drawn[i][1:], "")), squash(o)) {
			return false
		}
	}
	return true
}

// isSubmitPage reports whether d is the page that submits the prompt, which
// lists each question's header with its answer.
func isSubmitPage(d drawnPicker, qs []PromptQuestion) bool {
	return slices.Equal(d.labels, []string{"Submit answers", "Cancel"}) && !slices.ContainsFunc(qs, func(q PromptQuestion) bool {
		return !slices.ContainsFunc(d.question, func(line string) bool { return strings.HasPrefix(squash(line), squash(q.Header)+":") })
	})
}

// squash is s without white space.
func squash(s string) string {
	return strings.Map(func(r rune) rune {
		if unicode.IsSpace(r) {
			return -1
		}
		return r
	}, s)
}

// squashTabs is s without white space and the marks Claude Code draws on the
// line of tabs above a question.
func squashTabs(s string) string {
	return strings.Map(func(r rune) rune {
		if strings.ContainsRune("←→☐☒✔", r) {
			return -1
		}
		return r
	}, squash(s))
}

// promptAnswer is the answer to one question of a prompt: the number of one of
// its options, or a text.
type promptAnswer struct {
	option int
	text   string
}

// promptAnswers returns the answer to each ask of item, in order. It fails
// unless every ask has one answer, either an option or a text.
func promptAnswers(item Item, answers []Answer) ([]promptAnswer, error) {
	given := make([]promptAnswer, len(item.Asks))
	for _, a := range answers {
		i := slices.IndexFunc(item.Asks, func(ask Ask) bool { return ask.Key == a.Ask })
		n := i + 1
		typed := strings.TrimSpace(a.Text) != ""
		switch {
		case given[i] != promptAnswer{}:
			return nil, fmt.Errorf("two answers to question %d", n)
		case a.Option != "" && a.Text != "":
			return nil, fmt.Errorf("question %d has both an option and a text", n)
		case a.Option != "":
			o := slices.Index(item.Asks[i].Options, a.Option)
			if o < 0 {
				return nil, fmt.Errorf("question %d has no option %q", n, a.Option)
			}
			given[i].option = o + 1
		case typed:
			given[i].text = a.Text
		}
	}
	for i, a := range given {
		if a == (promptAnswer{}) {
			return nil, fmt.Errorf("question %d has no answer, and the prompt takes all of them at once", i+1)
		}
	}
	return given, nil
}

// maxDraftKeys bounds the keys that empty a text box, each of which takes away
// a line or a line break.
const maxDraftKeys = 100

// fillPrompt answers the questions qs of the prompt on t's screen, from
// whichever of its pages that shows, and submits it. Every key goes by the
// page the screen shows then, because once the prompt is gone the same key
// does something else, and because a number pressed in a text box is typed
// into it. At any other page than the expected one it stops.
func (in *Inbox) fillPrompt(ctx context.Context, t herdr.Terminal, qs []PromptQuestion, answers []promptAnswer) error {
	f := promptFill{in: in, ctx: ctx, t: t, qs: qs}
	answered, err := f.run(answers)
	if err == nil {
		return nil
	}
	name := func(from, to int) string {
		var names []string
		for i := from; i < to; i++ {
			names = append(names, fmt.Sprintf("%d (%s)", i+1, qs[i].Text))
		}
		if names == nil {
			return "none"
		}
		return strings.Join(names, ", ")
	}
	return fmt.Errorf("the prompt was not submitted. Answered: %s. Not answered: %s. %w", name(0, answered), name(answered, len(qs)), err)
}

// promptFill is one fillPrompt, and the page it last saw.
type promptFill struct {
	in   *Inbox
	ctx  context.Context
	t    herdr.Terminal
	qs   []PromptQuestion
	page promptPage
}

// run returns how many questions it answered.
func (f *promptFill) run(answers []promptAnswer) (answered int, err error) {
	if err := f.await("a page of the prompt", func(promptPage) bool { return true }); err != nil {
		return 0, err
	}
	for f.page.at > 0 {
		if err := f.leaveBox(); err != nil {
			return 0, err
		}
		if err := f.press("left", f.page.at-1); err != nil {
			return 0, err
		}
	}
	for i, a := range answers {
		if err := f.answer(a); err != nil {
			return i, err
		}
	}
	if err := f.in.Herdr.Keys(f.ctx, f.t.Address, "1"); err != nil {
		return len(answers), err
	}
	err = f.in.awaitScreen(f.ctx, f.t, func(screen string) bool {
		_, shown := readPage(screen, f.qs)
		return !shown
	})
	if err != nil {
		return len(answers), fmt.Errorf("the prompt did not go from the agent's screen: %w", err)
	}
	return len(answers), nil
}

// answer answers the question on the page. A draft in its text box goes first,
// also when the answer is an option, with which Claude Code would send the
// draft as a note.
func (f *promptFill) answer(a promptAnswer) error {
	next := f.page.at + 1
	if f.page.draft {
		if err := f.emptyBox(); err != nil {
			return err
		}
	}
	if a.option > 0 {
		if err := f.leaveBox(); err != nil {
			return err
		}
		return f.press(strconv.Itoa(a.option), next)
	}
	if !f.page.open {
		// A number opens the box only while it is empty.
		if err := f.do(strconv.Itoa(f.page.typed), "an empty text box", func(p promptPage) bool { return p.open && !p.draft }); err != nil {
			return err
		}
	}
	if err := f.in.Herdr.Answer(f.ctx, f.t.Address, a.text); err != nil {
		return err
	}
	return f.await(f.name(next), func(p promptPage) bool { return p.at == next })
}

// emptyBox moves the cursor to the page's text box and empties it.
func (f *promptFill) emptyBox() error {
	for f.page.cursor != f.page.typed {
		key, to := "down", f.page.cursor+1
		if f.page.cursor > f.page.typed {
			key, to = "up", f.page.cursor-1
		}
		if err := f.do(key, "the cursor on the next option", func(p promptPage) bool { return p.cursor == to }); err != nil {
			return err
		}
	}
	for range maxDraftKeys {
		if !f.page.draft {
			return nil
		}
		before := f.page.box()
		if err := f.do("ctrl+u", "a shorter draft in the text box", func(p promptPage) bool { return p.open && p.box() != before }); err != nil {
			return err
		}
	}
	return errors.New("the text box could not be emptied")
}

// leaveBox moves the cursor out of the page's text box, if that is open,
// emptying it first: a key that leaves it moves within a draft of several
// lines.
func (f *promptFill) leaveBox() error {
	if !f.page.open {
		return nil
	}
	if f.page.draft {
		if err := f.emptyBox(); err != nil {
			return err
		}
	}
	return f.do(claudeCodePicker.leaveBox, "a closed text box", func(p promptPage) bool { return !p.open })
}

// do presses key and waits for the same page in the state want asks for, which
// what names.
func (f *promptFill) do(key, what string, want func(promptPage) bool) error {
	if err := f.in.Herdr.Keys(f.ctx, f.t.Address, key); err != nil {
		return err
	}
	at := f.page.at
	return f.await(what, func(p promptPage) bool { return p.at == at && want(p) })
}

// press presses key and waits for page at.
func (f *promptFill) press(key string, at int) error {
	if err := f.in.Herdr.Keys(f.ctx, f.t.Address, key); err != nil {
		return err
	}
	return f.await(f.name(at), func(p promptPage) bool { return p.at == at })
}

func (f *promptFill) name(at int) string {
	if at == len(f.qs) {
		return "the page that submits the answers"
	}
	return fmt.Sprintf("question %d", at+1)
}

// await waits for a page that want accepts, which what names, and keeps it.
func (f *promptFill) await(what string, want func(promptPage) bool) error {
	err := f.in.awaitScreen(f.ctx, f.t, func(screen string) bool {
		p, ok := readPage(screen, f.qs)
		if !ok || !want(p) {
			return false
		}
		f.page = p
		return true
	})
	if err != nil {
		return fmt.Errorf("the agent's terminal did not show %s: %w", what, err)
	}
	return nil
}
