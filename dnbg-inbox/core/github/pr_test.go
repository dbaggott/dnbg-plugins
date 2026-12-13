package github

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/inbox"
)

// fakeGH answers every call with out, or err when set, and records the argv.
type fakeGH struct {
	out   string
	err   error
	calls [][]string
}

func (f *fakeGH) Run(_ context.Context, args ...string) ([]byte, error) {
	f.calls = append(f.calls, args)
	if f.err != nil {
		return nil, f.err
	}
	return []byte(f.out), nil
}

const prURLText = "https://github.com/o/r.x/pull/57"

// viewJSON is `gh pr view --json <viewFields>` output with a check in every
// state the summary counts, and a cancelled run of check a that a later run
// replaced.
const viewJSON = `{
  "title": "Add the thing",
  "state": "OPEN",
  "reviewDecision": "CHANGES_REQUESTED",
  "statusCheckRollup": [
    {"__typename": "CheckRun", "name": "a", "workflowName": "CI", "startedAt": "2026-12-13T10:00:00Z", "status": "COMPLETED", "conclusion": "CANCELLED"},
    {"__typename": "CheckRun", "name": "a", "workflowName": "CI", "startedAt": "2026-12-13T10:05:00Z", "status": "COMPLETED", "conclusion": "SUCCESS"},
    {"__typename": "CheckRun", "name": "a", "workflowName": "Lint", "startedAt": "2026-12-13T10:00:00Z", "status": "COMPLETED", "conclusion": "SKIPPED"},
    {"__typename": "CheckRun", "name": "c", "workflowName": "CI", "startedAt": "2026-12-13T10:00:00Z", "status": "COMPLETED", "conclusion": "FAILURE"},
    {"__typename": "CheckRun", "name": "d", "workflowName": "CI", "startedAt": "2026-12-13T10:00:00Z", "status": "IN_PROGRESS", "conclusion": ""},
    {"__typename": "CheckRun", "name": "h", "workflowName": "CI", "startedAt": "2026-12-13T10:00:00Z", "status": "COMPLETED", "conclusion": "STALE"},
    {"__typename": "StatusContext", "context": "e", "state": "SUCCESS"},
    {"__typename": "StatusContext", "context": "f", "state": "PENDING"},
    {"__typename": "StatusContext", "context": "g", "state": "ERROR"}
  ],
  "mergeable": "MERGEABLE",
  "mergeStateStatus": "BLOCKED",
  "additions": 120,
  "deletions": 7,
  "closingIssuesReferences": [
    {"number": 3, "url": "https://github.com/o/r.x/issues/3"},
    {"number": 9, "url": "https://github.com/o/r.x/issues/9"}
  ]
}`

func describe(t *testing.T, gh *fakeGH, url string) (string, []inbox.Fact, []inbox.Action, bool) {
	t.Helper()
	kind, facts, actions, ok, err := PRProvider{Runner: gh}.Describe(t.Context(), inbox.Item{Subject: &inbox.Subject{URL: url}})
	if err != nil {
		t.Fatalf("Describe(%s) err = %v; a provider must not fail the item", url, err)
	}
	return kind, facts, actions, ok
}

func openAction(url string) []inbox.Action {
	return []inbox.Action{{ID: ActOpen, Label: "Open", Kind: inbox.ActionNavigate, Scope: inbox.ScopeItem, Target: &inbox.Target{URL: url}}}
}

func TestDescribePR(t *testing.T) {
	gh := &fakeGH{out: viewJSON}
	kind, facts, actions, ok := describe(t, gh, prURLText)
	if !ok || kind != PRKind {
		t.Fatalf("ok = %v, kind = %q", ok, kind)
	}
	want := []inbox.Fact{
		{Name: FactTitle, Value: "Add the thing"},
		{Name: FactState, Value: "open"},
		{Name: FactReview, Value: "changes requested"},
		{Name: FactChecks, Value: "3 passing, 2 failing, 3 pending"},
		{Name: FactMergeable, Value: "mergeable (blocked)"},
		{Name: FactDiff, Value: "+120 -7"},
		{Name: FactCloses, Value: "https://github.com/o/r.x/issues/3, https://github.com/o/r.x/issues/9"},
	}
	if !reflect.DeepEqual(facts, want) {
		t.Errorf("facts = %+v\nwant %+v", facts, want)
	}
	if !reflect.DeepEqual(actions, openAction(prURLText)) {
		t.Errorf("actions = %+v", actions)
	}
	wantCalls := [][]string{{"pr", "view", prURLText, "--json", viewFields}}
	if !reflect.DeepEqual(gh.calls, wantCalls) {
		t.Errorf("gh calls = %q, want %q", gh.calls, wantCalls)
	}
}

func TestDescribeEmptyFields(t *testing.T) {
	gh := &fakeGH{out: `{"title":"t","state":"MERGED","reviewDecision":"","statusCheckRollup":[],"mergeable":"UNKNOWN","mergeStateStatus":"","additions":0,"deletions":0,"closingIssuesReferences":[]}`}
	_, facts, _, _ := describe(t, gh, prURLText)
	got := map[string]string{}
	for _, f := range facts {
		got[f.Name] = f.Value
	}
	want := map[string]string{
		FactTitle: "t", FactState: "merged", FactReview: "none", FactChecks: "none",
		FactMergeable: "unknown", FactDiff: "+0 -0", FactCloses: "none",
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("facts = %v, want %v", got, want)
	}
}

// A URL that is not a GitHub PR, or that carries characters outside the
// pattern, is left alone without a gh call.
func TestDescribeLeavesOtherURLsAlone(t *testing.T) {
	for _, url := range []string{
		"https://github.com/o/r/issues/5",
		"https://github.com/o/r/pull/5/files",
		"https://github.com/o/r/pull/0",
		"https://github.com/o/r/pull/05",
		"https://github.com/o/r/pull/5?x=1",
		"https://github.com/o/r/pull/5 --web",
		"https://github.com/o/r;id/pull/5",
		"https://github.com/o/r/x/pull/5",
		"https://github.com.evil/o/r/pull/5",
		"http://github.com/o/r/pull/5",
		"https://example.com/o/r/pull/5",
	} {
		gh := &fakeGH{out: viewJSON}
		kind, facts, actions, ok := describe(t, gh, url)
		if ok || kind != "" || facts != nil || actions != nil {
			t.Errorf("%s: claimed (ok=%v kind=%q facts=%v actions=%v)", url, ok, kind, facts, actions)
		}
		if len(gh.calls) != 0 {
			t.Errorf("%s: ran gh %q", url, gh.calls)
		}
	}
}

func TestDescribeUnreadablePR(t *testing.T) {
	for name, gh := range map[string]*fakeGH{
		"gh fails":       {err: errors.New("gh pr: exit status 1: could not resolve host")},
		"gh prints junk": {out: "<html>"},
		"gh prints null": {out: "null"},
		"gh prints {}":   {out: "{}"},
	} {
		kind, facts, actions, ok := describe(t, gh, prURLText)
		if !ok || kind != PRKind {
			t.Errorf("%s: ok = %v, kind = %q", name, ok, kind)
		}
		if len(facts) != 1 || facts[0].Name != FactError || facts[0].Value == "" {
			t.Errorf("%s: facts = %+v, want one error fact", name, facts)
		}
		if !reflect.DeepEqual(actions, openAction(prURLText)) {
			t.Errorf("%s: actions = %+v", name, actions)
		}
	}
}
