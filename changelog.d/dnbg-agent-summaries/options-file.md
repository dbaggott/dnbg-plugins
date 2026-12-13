`summary_dir` and `data_dir` now come from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_AGENT_SUMMARIES_<KEY>`, and no
longer from `/plugin configure`. Summary files now default to
`~/.local/share/dnbg-plugins/agent-summaries/`. With `dnbg-workflow` installed,
the first session after updating copies the settings you had and moves existing
files from `~/.claude/dnbg`, and `/dnbg-workflow:setup` changes the settings.
Without it nothing is copied or moved: set your settings in the file, and move
`~/.claude/dnbg/agent-summaries` yourself or set `summary_dir` to it.
