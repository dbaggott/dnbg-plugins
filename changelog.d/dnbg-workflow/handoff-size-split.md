The context size at which a ready PR is handed to a fresh shepherd is now two
settings. In your own session it rises from 100K to 200K tokens, so a mid-sized
PR no longer asks you for a `/clear` and a pasted prompt at ready; an author the
orchestrator dispatched still hands off at 100K, where it costs you nothing.
Change either with `/plugin configure dnbg-workflow` (`main_session_handoff_size`,
`dispatched_handoff_size`), and `/dnbg-workflow:setup` shows the values in force.

## Migration
The 200K default assumes a 1M-token context window. On a 200K window the session
compacts before it gets there, so set `main_session_handoff_size` to `100000`.
