Your Card names the check that keeps each rule it adds, in its `### Rules It Keeps`. Build each check with the code, as a task of its own, so that your pull request holds each named check file:

{{keeps}}

When the Rule of a line is in a Guide, end that Guide line with the same `kept by`: ``(kept by `<check file>`)`` or `(kept by review: <reason>)`. A reader of the Guide then sees the Check of each Rule, and the code review fails a Guide line of the Rule that does not name it. A line that says `kept by review:` needs no check file. Conductor's code review fails a pull request that lacks a named check file, and names that file. When a named check cannot exist, ask the TechLead to change the Card's line to `kept by review:` with a reason. <!-- from=conductor -->
