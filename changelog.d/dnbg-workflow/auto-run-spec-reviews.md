New option `auto_run_spec_reviews`, off by default, set with
`/plugin configure dnbg-workflow`. When it is on, an issue an agent files in your
own session goes straight to a spec reviewer without asking "Spec-review <issue>
now?", unless you said beforehand not to review it. "Who runs the spec review?"
is also answered with a spawned reviewer. While it is off, those questions point
you at the option. `/dnbg-workflow:setup` shows whether it is on.
