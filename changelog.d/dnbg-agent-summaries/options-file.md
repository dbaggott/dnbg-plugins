`summary_dir` and `data_dir` now come from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_AGENT_SUMMARIES_<KEY>`, and no
longer from `/plugin configure`. With `dnbg-workflow` installed, the first
session after updating copies the values you had, and `/dnbg-workflow:setup`
changes them; without it, set them in the file. Summary files now default to
`~/.local/share/dnbg-plugins/agent-summaries/`.
