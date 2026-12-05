Conductor can run a Check of a Card again. Use this when a Check keeps a saved result that is wrong, for example when
an outside tool failed or a model call timed out. Do not push an empty commit, and do not edit the Card, to force a
new run.

Send the Command `run_check_again` to the API of Conductor: `POST /api/commands/run_check_again` with the JSON body
`{"card": "<repo>#<n>", "check": "<Check>"}`. Conductor drops the saved result of that Check for the Card and runs
the Check again. When the Check stops the Card, Conductor runs its fix once more, such as the code review of
`CodeReviewPassed`.

The Checks that you can run again:

{{checks}}
