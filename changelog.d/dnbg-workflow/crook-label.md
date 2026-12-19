The hooks that show your agents' asks in crook, the operator inbox, now write
one `crook` label on the agent's Herdr terminal, holding the turn's asks and any
question prompt, in place of the `inbox.ask` and `inbox.prompt` labels. They are now
`write-crook-label.sh` and `write-crook-prompt.sh`.
Update crook (https://github.com/dbaggott/crook) to its release that reads the
`crook` label together with this one: an older crook shows no cards from these
hooks, and a newer crook shows none from an older dnbg-workflow.
