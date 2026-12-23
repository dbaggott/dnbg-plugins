New `queue` skill: give an agent an ordered list of issues, as in `queue <issue
URL> <issue URL>`, and each is resolved in turn by a normal agent session of its
own. The next session starts once the issue before it closes, and no model runs
while the queue waits.

You answer each session's questions and make its merge yourself. Nothing
supervises the sessions, so issues that need coordinating still belong in
`orchestrate`. When the queue waits on an issue that none of its sessions is
working on, it tells the session you launched it from. It needs Herdr.
