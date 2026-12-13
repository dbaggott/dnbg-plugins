Settings now live in `~/.config/dnbg/config.json`, one file for every dnbg
plugin, instead of Claude Code's plugin settings, and `/plugin configure` no
longer sets them: change one with `/dnbg-workflow:setup` or in the file. A
`DNBG_<KEY>` environment variable overrides any of them. The first session
after updating copies the settings you had into the file and says so.

Retrospectives, findings and the other files dnbg keeps now default to
`~/.local/share/dnbg`. An existing `~/.claude/dnbg` is moved there at the first
session start and left behind as a link, unless you set `data_dir`.
