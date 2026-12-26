# One Browser Job Makes Each Shared Result Once

**Date:** Sat 2026-12-26

**Status:** accepted. The TechLead chose option A in
[card 774: The browser tests share one run of the Storybook pictures and one stylesheet, instead of making them again in each test file](https://git.dendral.net/dendral/conductor/issues/774),
and the Owner moved the Card into Build. The Engineer chose points 3 and 5.

## Context

The browser jobs `e2e-1` and `e2e-2` are the slowest part of most pull requests. Each test file was written to run
alone, so it made all that it needs. Three test files each took all the Storybook pictures, and twelve each built the
same stylesheet. The CI runner has no graphics card, so Chromium draws the moving hero of the start page at about 4
frames a second. That took about half of all the time of Chromium.

## Decision

1. **The test files of one job share each result.** The first caller makes the Storybook pictures or the stylesheet, and
   each later caller gets the same result. When the pictures fail, each test file that checks them fails.
2. **The test files of the Storybook pictures stand in one part.** Each part is a job of its own, so two parts would take
   the pictures twice.
3. **The result lives in the memory of the one `mix test` of the job.** So no result of an older commit can pass a test.
4. **The start page opens with reduced motion.** A test that needs motion says so.
5. **A check that proves nothing on a still page keeps its run with motion**, such as "nothing moves", also when it does
   not look at the hero.

Rejected alternatives:

- **Take the Storybook pictures out of the tests of cards 182 and 203** (option B). Their scenarios promise that each
  component matches its story states.
- **A faster browser** (option C). About three quarters of the test time needs the pictures and the motion of real
  Chromium. A faster browser for the rest saves at most about 1 minute in each job.
- **Fewer pictures of the hero in the app itself** (option D). The visitors have a graphics card, so the app would
  change only for the tests.

## Consequences

- In the first CI run, the two jobs together took 14:41. The median of the 5 runs before was 18:01.
- The first test file that asks for a shared result pays its time, so the time of a file depends on the order of the
  files.
- A new test that needs the moving hero must ask for it. Without that, it sees the still picture.
- A new test file that checks the Storybook pictures must stand in the same part as the others. A unit test fails until
  it does.
