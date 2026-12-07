The reviewer now posts its reviews through a script, `post-review.sh`, instead
of filling in a shell recipe. The script checks that the PR has not moved, pins
the review to the commit that was read, posts it as the bot, and after a GitHub
server error looks for the review rather than posting it twice. What a review
says, and how it looks on the PR, is unchanged.
