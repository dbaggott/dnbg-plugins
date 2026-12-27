# shellcheck shell=bash disable=SC2034  # read by options.sh
# dnbg-workflow's options: their keys, types and defaults, and the rules only
# its keys need. Sourced by options.sh, which says what each part means.

OPTIONS_PLUGIN=dnbg-workflow
OPTIONS_KEYS="owners issues_as_operator worktree_path claim_label data_dir retrospective_dir findings_dir retrospectives version_stamp auto_run_spec_reviews auto_start_pr_reviewer setup_notice main_session_handoff_size dispatched_handoff_size"

# The namespace every claim label has to sit in. `issue-workflow`'s in-progress
# check matches this prefix rather than an enumerated list, so that any
# claimant is seen without this plugin knowing about it. A label outside it
# makes this plugin's claims invisible to every other claimant and theirs
# invisible here: two workers on one issue.
CLAIM_LABEL_NAMESPACE='assigned:'

option_type() {  # <key>
  case "$1" in
    owners) echo logins ;;
    worktree_path) echo path ;;
    data_dir | retrospective_dir | findings_dir) echo dir ;;
    retrospectives | version_stamp | auto_run_spec_reviews | auto_start_pr_reviewer) echo bool ;;
    setup_notice) echo bool-on ;;
    main_session_handoff_size | dispatched_handoff_size) echo size ;;
    *) echo string ;;
  esac
}

# The handoff sizes are the token counts at which `git-workflow`'s "Handing off
# at ready" hands a ready PR to a fresh shepherd context.
option_default() {  # <key>
  case "$1" in
    worktree_path) printf '.worktrees' ;;
    claim_label) printf 'assigned:agent-session' ;;
    data_dir) default_data_dir ;;
    retrospective_dir) printf '%s/retrospectives' "$(option data_dir)" ;;
    findings_dir) printf '%s/findings' "$(option data_dir)" ;;
    retrospectives | version_stamp | auto_run_spec_reviews | auto_start_pr_reviewer) printf false ;;
    setup_notice) printf true ;;
    main_session_handoff_size) printf 200000 ;;
    dispatched_handoff_size) printf 150000 ;;
  esac
}

option_rejection() {  # <key> <value>
  case "$1" in
    worktree_path) worktree_path_rejection "$2" ;;
    claim_label) claim_label_rejection "$2" ;;
    issues_as_operator) repos_rejection "$2" ;;
  esac
}

# A list entry names one repo: an owner alone would cover repos nobody named.
repos_rejection() {  # <configured-value>
  local name='[[:alnum:]_.-]+/[[:alnum:]_.-]+'
  [[ "$1" =~ ^$name([[:space:]]*,[[:space:]]*$name)*$ ]] ||
    printf "it is not a list of \`owner/name\` repos with commas between"
}

# Whether an issue in <repo> may be filed under the operator's own login.
may_file_as_operator() {  # <owner/name, with or without github.com in front>
  local repo list
  repo=${1#https://}; repo=${repo#github.com/}; repo=${repo%/}; repo=${repo%.git}
  repo=$(change_case "$UPPER_LETTERS" "$LOWER_LETTERS" "$repo")
  list=$(option issues_as_operator)
  list=$(change_case "$UPPER_LETTERS" "$LOWER_LETTERS" "${list//[[:space:]]/}")
  case ",$list," in
    *",$repo,"*) [ -n "$repo" ] ;;
    *) return 1 ;;
  esac
}

# A worktree root is repo-relative: an absolute or `~` path puts worktrees where
# `.gitignore` cannot cover them and `git-workflow`'s cleanup does not look, and
# a `..` segment escapes the same way while looking relative. The value is also
# rendered into text an agent retypes as a shell command, hence the leading `-`
# and the character rule.
worktree_path_rejection() {  # <configured-value>
  # A `case` pattern matching the literal `~` the operator typed.
  # shellcheck disable=SC2088
  case "${1:-}" in
    /*) printf 'it is an absolute path' ;;
    '~' | '~/'*) printf 'it is a home-relative path' ;;
    '..' | '../'* | *'/..' | *'/../'*) printf "it contains a \`..\` segment that escapes the repo" ;;
    -*) printf 'it starts with a dash, which git reads as an option rather than a path' ;;
    *) path_charset_rejection "$1" ;;
  esac
}

# The bare namespace is matched first: `assigned:` passes the prefix test while
# naming no claimant.
claim_label_rejection() {  # <configured-value>
  case "${1:-}" in
    "$CLAIM_LABEL_NAMESPACE")
      printf "it is the bare \`%s\` namespace with nothing after the colon" "$CLAIM_LABEL_NAMESPACE" ;;
    "$CLAIM_LABEL_NAMESPACE"*) ;;
    *) printf "it is outside the \`%s\` namespace" "$CLAIM_LABEL_NAMESPACE" ;;
  esac
}
