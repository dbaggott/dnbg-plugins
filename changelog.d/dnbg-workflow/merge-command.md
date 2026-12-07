The merge command in `git-workflow`'s handoff is now chosen by a script instead
of by the agent applying several pages of rules, so the same PR state always
gives the same command. The handoff looks the same. Agents also load less: the
rules are gone from the merge instructions, and a session no longer reads the
repo's merge settings up front.
