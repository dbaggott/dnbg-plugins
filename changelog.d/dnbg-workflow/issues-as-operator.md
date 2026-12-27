New option `issues_as_operator`, empty by default: a list of repos, such as
`acme/app`, where agents file issues under your own login instead of the author
bot's. It is for a project whose automation acts only on issues its owner opens,
which until now ignored every issue an agent filed there.

In those repos an agent shows you the whole issue and files it only once you
approve, and no spec review runs, since filing can start the work. Pull
requests, reviews and comments still come from the bots. Ask
`/dnbg-workflow:setup` to set it.
