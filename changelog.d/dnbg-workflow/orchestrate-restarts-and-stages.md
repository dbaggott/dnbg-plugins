A scheduled `orchestrate` restart now hands its issues to the next session,
which picks them up without asking whether its predecessor is gone. It still
asks after a predecessor that died.

`project-status` now offers a tracking issue's closeout PR for merging only
once it is out of draft and approved at its latest commit. Until then it says
to keep orchestrating. It also counts an open PR in a multi-repo change's other
repo as work in progress.

Inside an orchestrated run, an author that builds a departure from the issue
without asking first is sent back to post the question. Each new decision gets
an ID no earlier decision on the issue has used. A change the operator
volunteers in conversation is recorded on the issue, so a restart no longer
loses it.
