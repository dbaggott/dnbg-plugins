`standard_model` now comes from dnbg's settings file,
`~/.config/dnbg/config.json`, and no longer from `/plugin configure`; the first
session after updating `dnbg-workflow` copies the value you had. Transcript
copies go under the shared `data_dir`, now `~/.local/share/dnbg` by default.
A `data_dir` you set for this plugin alone is not copied: set `data_dir` in the
file to keep it.
