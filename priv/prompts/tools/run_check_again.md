Run one Check of a Card again. Use it when a Check keeps a saved result that is wrong, for example when an outside
tool failed or a model call timed out. Conductor drops the saved result and runs the Check again; when the Check
stops the Card, Conductor runs its fix once more, such as the code review of `CodeReviewPassed`. Do not push an empty
commit to force a new run. Do not edit the Card for it.
