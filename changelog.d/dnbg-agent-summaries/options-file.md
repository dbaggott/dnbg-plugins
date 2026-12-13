`summary_dir` now comes from dnbg's settings file, `~/.config/dnbg/config.json`,
and no longer from `/plugin configure`; the first session after updating
`dnbg-workflow` copies the value you had. Summary files now default to
`~/.local/share/dnbg/agent-summaries/`, and the `data_dir` this plugin had is
replaced by `dnbg-workflow`'s.
