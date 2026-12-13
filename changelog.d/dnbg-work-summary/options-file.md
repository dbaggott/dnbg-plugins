`owners` now comes from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_WORK_SUMMARY_OWNERS`, and no
longer from `/plugin configure`. With `dnbg-workflow` installed, the first
session after updating copies the value you had, and `/dnbg-workflow:setup`
changes it. Without it nothing is copied: set it in the file, or a recap asks
each time.
