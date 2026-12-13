# shellcheck shell=bash disable=SC2034  # read by options.sh
# dnbg-comforts' options: their keys, types and defaults. Sourced by options.sh,
# which says what each part means.

OPTIONS_PLUGIN=dnbg-comforts
OPTIONS_KEYS="data_dir standard_model"

option_type() {  # <key>
  case "$1" in
    data_dir) echo dir ;;
    *) echo string ;;
  esac
}

option_default() {  # <key>
  case "$1" in
    data_dir) default_data_dir ;;
    standard_model) printf opus ;;
  esac
}
