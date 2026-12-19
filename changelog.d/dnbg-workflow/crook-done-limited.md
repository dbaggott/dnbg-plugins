The hooks that show your agents' asks in crook, the operator inbox, now write
version 3 of the `crook` label. A turn that ends on `**Done:** nothing is
running; this session can be closed` asks crook to offer Close terminal, and a
Claude Code turn stopped by the account's usage limit shows as a usage-limit
card instead of an error.
Update crook (https://github.com/dbaggott/crook) to its release that reads
version 3 together with this one: an older crook shows no cards from these
hooks, and a newer crook shows none from an older dnbg-workflow.
