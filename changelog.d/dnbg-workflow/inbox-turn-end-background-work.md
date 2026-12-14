Under Herdr, the inbox now shows the card a turn asks for even when the session
ends its turn with a background task or agent still running, as every merge
handoff does with its merge watch. Before, no card appeared for such a turn,
not even the generic one. The inbox's turn-end label now also records when the
next turn starts, so update `dnbg-inbox` to a build from this release: an older
one shows "the inbox.ask label could not be read" on every card.
