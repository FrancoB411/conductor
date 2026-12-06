Your Card names the check that keeps each rule it adds, in its `### Rules It Keeps`. Build each check with the code, as a task of its own, so that your pull request holds each named check file:

{{keeps}}

A line that says `kept by review:` needs no check file. Conductor's code review fails a pull request that lacks a named check file, and names that file. When a named check cannot exist, ask the TechLead to change the Card's line to `kept by review:` with a reason. <!-- from=conductor -->
