Your Card names the check that enforces each rule it adds, in its `### Enforced Rules`. Build each check with the code, as a task of its own, so that your pull request holds each named check file:

{{enforced_rules}}

When the Rule of a line is in a Guide, end that Guide line with the same check: ``(kept by `<check file>`)`` or `(checked by review: <reason>)`. A reader of the Guide then sees the Check of each Rule, and the code review fails a Guide line of the Rule that does not name it. A line that says `checked by review:` needs no check file. Conductor's code review fails a pull request that lacks a named check file, and names that file. When a named check cannot exist, ask the TechLead to change the Card's line to `checked by review:` with a reason. <!-- from=conductor -->
