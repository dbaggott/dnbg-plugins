A new hook makes the push notification before a picker dependable. When a main
session asks you a multiple-choice question without having sent a notification
since your last message or its last question, the question is held back once
and the session is told to notify first. A notification the app chose not to
deliver, because the terminal was active, still counts. Subagents are not
affected, and a harness without push notifications is held back at most once
per question.
