New option `issues_as_operator`, empty by default: a list of repos, such as
`acme/app`, where an agent may file an issue under your own login instead of the
author bot's. It is for a project whose automation acts only on issues its owner
opens, which until now ignored every issue an agent filed there.

An agent does so only for work you want that automation to do, and only once you
approve the exact text. Other issues there, and all pull requests, reviews and
comments, still come from the bots. Ask `/dnbg-workflow:setup` to set it.
