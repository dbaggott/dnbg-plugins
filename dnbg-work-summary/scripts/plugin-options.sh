# shellcheck shell=bash disable=SC2034  # read by options.sh
# dnbg-work-summary's options: their keys, types and defaults. Sourced by
# options.sh, which says what each part means.

OPTIONS_PLUGIN=dnbg-work-summary
OPTIONS_KEYS="owners"

option_type() { echo logins; }

# Empty: with no owners a recap asks which to search.
option_default() { :; }
