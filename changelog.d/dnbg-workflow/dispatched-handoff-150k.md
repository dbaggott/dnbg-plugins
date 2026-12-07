`orchestrate` now hands a ready PR from its author to a fresh shepherd at 150K
tokens of author context, up from 100K. Measured handoffs of smaller contexts
mostly cost more than they saved. A `dispatched_handoff_size` you set yourself
still applies, and the size for your own sessions stays at 200K.
