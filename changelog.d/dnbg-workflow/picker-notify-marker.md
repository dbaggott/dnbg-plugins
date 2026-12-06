Fixed the picker hook blocking questions that a push notification did precede.
It read the session transcript, which Claude Code writes late, so it often missed
a notification made moments before. It now tracks the notification in a small
marker file per session, kept in the plugin's data directory, and no longer reads
the transcript.

A question sent in the same message as its notification can still be blocked
once if Claude Code starts both at the same instant; asking again goes through.
