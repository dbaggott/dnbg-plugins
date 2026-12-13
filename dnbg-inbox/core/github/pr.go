// Package github is the subject provider for GitHub pull requests: it reads a
// PR's facts with `gh` and gives its card an Open action.
//
// Every call goes through a Runner, so a test substitutes one that answers
// from fixtures and records the argv each call would have run.
package github

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"regexp"
	"strings"
	"time"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

// PRKind is the subject kind of a GitHub pull request, which actions on a PR
// key on.
const PRKind = "github-pr"

// prURL is the PR_URL pattern of dnbg-workflow/scripts/merge-command.sh. Its
// parts become `gh`'s argv, so only characters GitHub allows in a name get
// through.
var prURL = regexp.MustCompile(`^https://github\.com/([A-Za-z0-9_-]+/[A-Za-z0-9._-]+)/pull/([1-9][0-9]*)$`)

// viewFields are the fields of `gh pr view --json` the facts come from.
const viewFields = "title,state,reviewDecision,statusCheckRollup,mergeable,mergeStateStatus,additions,deletions,closingIssuesReferences"

// ViewTimeout bounds the `gh` call, so an unreachable GitHub costs a card its
// facts rather than holding up `ls`.
const ViewTimeout = 20 * time.Second

// Fact names.
const (
	FactTitle     = "title"
	FactState     = "state"
	FactReview    = "review"
	FactChecks    = "checks"
	FactMergeable = "mergeable"
	FactDiff      = "diff"
	FactCloses    = "closes"
	// FactError replaces the others when the PR could not be read.
	FactError = "error"
)

// ActOpen is the id of the action that opens the PR in a browser.
const ActOpen = "open"

// Runner runs `gh` with args and returns what it printed on stdout.
type Runner interface {
	Run(ctx context.Context, args ...string) ([]byte, error)
}

// ExecRunner runs the `gh` found on PATH.
type ExecRunner struct{}

func (ExecRunner) Run(ctx context.Context, args ...string) ([]byte, error) {
	cmd := exec.CommandContext(ctx, "gh", args...)
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		if msg := strings.TrimSpace(stderr.String()); msg != "" {
			return nil, fmt.Errorf("gh %s: %w: %s", args[0], err, msg)
		}
		return nil, fmt.Errorf("gh %s: %w", args[0], err)
	}
	return out, nil
}

// PRProvider describes a subject whose URL is a GitHub pull request.
type PRProvider struct {
	Runner Runner
}

func (PRProvider) Name() string { return "github-pr" }

// Describe claims a subject whose URL matches prURL and leaves any other
// alone. A PR it cannot read still gets its kind and Open action, with an
// error fact in place of the others, so GitHub being unreachable never fails
// `ls`.
func (p PRProvider) Describe(ctx context.Context, item inbox.Item) (string, []inbox.Fact, []inbox.Action, bool, error) {
	m := prURL.FindStringSubmatch(item.Subject.URL)
	if m == nil {
		return "", nil, nil, false, nil
	}
	url := "https://github.com/" + m[1] + "/pull/" + m[2]
	open := inbox.Action{
		ID: ActOpen, Label: "Open", Kind: inbox.ActionNavigate, Scope: inbox.ScopeItem,
		Target: &inbox.Target{URL: url},
	}
	ctx, cancel := context.WithTimeout(ctx, ViewTimeout)
	defer cancel()
	var pr prView
	out, err := p.Runner.Run(ctx, "pr", "view", url, "--json", viewFields)
	if err == nil {
		err = json.Unmarshal(out, &pr)
	}
	if err != nil {
		facts := []inbox.Fact{{Name: FactError, Value: "could not read the PR from GitHub: " + err.Error()}}
		return PRKind, facts, []inbox.Action{open}, true, nil
	}
	return PRKind, pr.facts(), []inbox.Action{open}, true, nil
}

// prView is the part of `gh pr view --json <viewFields>` the facts use.
type prView struct {
	Title             string `json:"title"`
	State             string `json:"state"`
	ReviewDecision    string `json:"reviewDecision"`
	StatusCheckRollup []struct {
		// Typename is CheckRun, which has Status and Conclusion, or
		// StatusContext, which has State.
		Typename   string `json:"__typename"`
		Status     string `json:"status"`
		Conclusion string `json:"conclusion"`
		State      string `json:"state"`
	} `json:"statusCheckRollup"`
	Mergeable               string `json:"mergeable"`
	MergeStateStatus        string `json:"mergeStateStatus"`
	Additions               int    `json:"additions"`
	Deletions               int    `json:"deletions"`
	ClosingIssuesReferences []struct {
		URL string `json:"url"`
	} `json:"closingIssuesReferences"`
}

func (pr prView) facts() []inbox.Fact {
	mergeable := words(pr.Mergeable)
	if pr.MergeStateStatus != "" {
		mergeable += " (" + words(pr.MergeStateStatus) + ")"
	}
	closes := make([]string, len(pr.ClosingIssuesReferences))
	for i, c := range pr.ClosingIssuesReferences {
		closes[i] = c.URL
	}
	return []inbox.Fact{
		{Name: FactTitle, Value: pr.Title},
		{Name: FactState, Value: words(pr.State)},
		{Name: FactReview, Value: words(pr.ReviewDecision)},
		{Name: FactChecks, Value: pr.checks()},
		{Name: FactMergeable, Value: mergeable},
		{Name: FactDiff, Value: fmt.Sprintf("+%d -%d", pr.Additions, pr.Deletions)},
		{Name: FactCloses, Value: orNone(strings.Join(closes, ", "))},
	}
}

// checks counts the rollup's checks as passing, failing and pending, by the
// GraphQL enums CheckStatusState, CheckConclusionState and StatusState.
func (pr prView) checks() string {
	if len(pr.StatusCheckRollup) == 0 {
		return "none"
	}
	var passing, failing, pending int
	for _, c := range pr.StatusCheckRollup {
		result := c.State
		if c.Typename == "CheckRun" {
			result = c.Conclusion
			if c.Status != "COMPLETED" {
				result = "PENDING"
			}
		}
		switch result {
		case "SUCCESS", "NEUTRAL", "SKIPPED":
			passing++
		case "PENDING", "EXPECTED":
			pending++
		default:
			failing++
		}
	}
	return fmt.Sprintf("%d passing, %d failing, %d pending", passing, failing, pending)
}

// words turns a GraphQL enum value such as CHANGES_REQUESTED into
// "changes requested", and an absent one into "none".
func words(enum string) string {
	return orNone(strings.ToLower(strings.ReplaceAll(enum, "_", " ")))
}

func orNone(s string) string {
	if s == "" {
		return "none"
	}
	return s
}
