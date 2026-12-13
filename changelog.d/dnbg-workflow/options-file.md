Settings now live in `~/.config/dnbg-plugins/config.json`, with a section for
each dnbg plugin, instead of Claude Code's plugin settings, and `/plugin
configure` no longer sets them: `/dnbg-workflow:setup` offers every installed
dnbg plugin's settings, or edit the file. A `DNBG_<PLUGIN>_<KEY>` environment
variable, such as `DNBG_WORKFLOW_OWNERS`, overrides one. The first session
after updating copies each plugin's settings into its section and says so.

dnbg's directories are renamed `dnbg-plugins`. The bots' settings move from
`~/.config/dnbg` to `~/.config/dnbg-plugins`, and retrospectives and findings
from `~/.claude/dnbg` to `~/.local/share/dnbg-plugins`. Both moves happen at
the first session start and leave a link at the old path.
