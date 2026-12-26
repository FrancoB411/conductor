# CI Splits the Browser Tests by Measured Time

**Date:** Sat 2026-12-26

**Status:** accepted. The TechLead chose points 1 to 3 in
[card 771: CI splits the browser tests by the time of every test file, instead of giving each new file to the slow job e2e-2](https://git.dendral.net/dendral/conductor/issues/771),
and the Owner approved the Card. The Engineer chose point 4.

## Context

The job `e2e-1` ran a list of test files that a person wrote, and `e2e-2` ran every other file. So each new browser test
file went to `e2e-2`. The 90th percentile of its run time grew to 13 min 53 s, and that of `e2e-1` was 7 min 18 s. The
test of the balance counted a file with no measured time as 0 seconds, so it stayed green.

The split alone was not enough: an even split would end each job at about 9 minutes. Many test files started Playwright
once for each browser test, so one of its two workers had no work.

## Decision

1. **The code picks the parts from the measured time of each file.** It takes the longest file first, and gives each to
   the part with less time. Files that share work stay in one part, as one group.
2. **A browser test file with no measured time fails the test suite.** The message names the file and the command that
   measures it.
3. **A test file starts Conductor and Playwright once, where its browser tests allow it.** Then both workers have work.
4. **Browser tests that change the server keep their order.** Two of them at the same time would change one world. So
   only the files of the side menu and the landing page run their browser tests at the same time.

Rejected alternatives:

- **A third job, `e2e-3`.** It adds about 2 minutes of start work to each CI run, and takes one more place of the runner.
- **More Playwright workers in each job.** The CI jobs and the Engineers share the cores of one machine.
- **A move of the longest new files to part 1 by hand.** The next new file brings the problem back.

## Consequences

- Nobody edits a list of the parts. A Card that adds a browser test file adds one line with its time.
- A measured time can become old when a file gets slower. No test sees that. The CI Sensor warns the TechLead when a
  browser job nears its budget of 8 minutes.
- When one browser test of a shared run fails, each scenario of that test file fails. The output names the browser test.
