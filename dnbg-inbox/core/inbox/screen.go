package inbox

import "strings"

// harnessChrome removes a harness's own interface from the bottom of its
// screen, keyed by the app its status names. A harness not listed keeps
// every line.
var harnessChrome = map[string]func(lines []string) []string{
	"claude-code": claudeCodeOutput,
}

// AgentOutput returns the screen text with the interface the agent's harness
// draws below its output removed, or the text unchanged for a harness it
// does not know.
func AgentOutput(app, text string) string {
	trim, ok := harnessChrome[app]
	if !ok {
		return text
	}
	return strings.Join(trim(strings.Split(text, "\n")), "\n")
}

// claudeCodeOutput cuts Claude Code's screen at the top rule of its input
// box (a line of ─ whose next line is the ❯ prompt), which drops the box and
// the footer under it, then drops the lines between the transcript and the
// box: the turn's "✻ … for 5s" line and any status line. The transcript is
// the ⏺ entries and their two-space continuation lines. A screen without
// the input box is left whole, since what is on it is not known.
func claudeCodeOutput(lines []string) []string {
	box := -1
	for i := len(lines) - 2; i >= 0; i-- {
		if isRule(lines[i]) && strings.HasPrefix(strings.TrimSpace(lines[i+1]), "❯") {
			box = i
			break
		}
	}
	if box < 0 {
		return lines
	}
	end := box
	for end > 0 && !isTranscript(lines[end-1]) {
		end--
	}
	if end == 0 {
		return lines[:box]
	}
	return lines[:end]
}

func isRule(line string) bool {
	line = strings.TrimSpace(line)
	return line != "" && strings.Trim(line, "─") == ""
}

func isTranscript(line string) bool {
	if strings.HasPrefix(line, "⏺") {
		return true
	}
	rest, ok := strings.CutPrefix(line, "  ")
	return ok && rest != "" && rest[0] != ' '
}
