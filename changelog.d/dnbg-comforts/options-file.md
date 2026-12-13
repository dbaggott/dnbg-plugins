`standard_model` and `data_dir` now come from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_COMFORTS_<KEY>`, and no longer
from `/plugin configure`. Transcript copies now default to
`~/.local/share/dnbg-plugins/transcripts/`. With `dnbg-workflow` installed, the
first session after updating copies the settings you had and moves your
existing copies from `~/.claude/dnbg`. Without it nothing is copied or moved:
set your settings in the file, and move `~/.claude/dnbg/transcripts` yourself
or set `data_dir` to `~/.claude/dnbg`.
