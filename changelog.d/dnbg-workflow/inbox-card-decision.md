Under Herdr, the inbox writer now records the agent's process id in each label
it writes, so a new agent started in the same terminal no longer inherits the
previous agent's cards or dismissals. Update `dnbg-inbox` to a build from this
release: an older one cannot read the new label, and a newer one shows a
"stopped" card for an agent whose label an older dnbg-workflow wrote, until the
updated writer next writes it.
