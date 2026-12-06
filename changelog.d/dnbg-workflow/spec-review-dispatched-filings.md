An issue filed by an agent that `orchestrate` dispatched now gets the spec-review
offer you get for an issue filed in your own session ("Spec-review it now?", or
straight to the review with `auto_run_spec_reviews` on). Before, its review was
skipped and the `review <URL> as a spec` prompt sat unseen in the agent's report.
The orchestrator answers the review's rounds alongside the run and collects its
result at the end.
