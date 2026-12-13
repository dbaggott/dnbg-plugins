# shellcheck shell=bash disable=SC2034  # read by options.sh
# dnbg-agent-summaries' options: their keys, types and defaults. Sourced by
# options.sh, which says what each part means.

OPTIONS_PLUGIN=dnbg-agent-summaries
OPTIONS_KEYS="data_dir summary_dir"

option_type() { echo dir; }

option_default() {  # <key>
  case "$1" in
    data_dir) default_data_dir ;;
    summary_dir) printf '%s/agent-summaries' "$(option data_dir)" ;;
  esac
}
