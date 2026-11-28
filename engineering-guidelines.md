# Engineering guidelines

How we build in every app. Our stack: Elixir, Phoenix, LiveView, Tailwind (see PHOENIX.md). These are guidelines, not laws: use judgment, and say in your plan when you depart from one, and why.

## 1. How we work

- **Start from the scenarios.** Scenarios are declarative: plain words that say what a person does and sees, never how the code does it, so they stay true when the implementation changes. Copy the card's scenarios into tests and see them fail. Write the tests for each part and see them fail. Then write the code.
- **When you build something new, reuse first, like a lazy senior engineer.** First understand the problem: read the code the change touches, and trace the real flow. Then ask these questions in order, and stop at the first yes:
  1. Does this need to exist at all?
  2. Is this a known problem with a standard fix? Look in the problems-and-fixes table.
  3. Does this repo already have a module or pattern that does it?
  4. Does the Elixir or Erlang/OTP standard library do it?
  5. Does a platform feature cover it: Phoenix, LiveView, Ecto, Postgres?
  6. Does a dependency in mix.exs already do it?
  7. Is there a maintained library or an industry-standard way?
  8. Can it be done in one line?

  Only then write a test that fails, then the least code that makes it pass. Say in your plan why each earlier answer was no.
- **When you fix a bug, find its root cause.** Fix the cause, not the place the bug showed up. When the cause is a shared function, fix it once, for every caller.
- **Fail fast.** Run the cheapest check first, and stop at the first failure.
- **When you cut a corner on purpose, mark it.** Write a `# shortcut:` comment where the code cuts the corner: what it cannot handle, and how to do it properly later. A cut corner nobody can see becomes a bug later.
- **Keep the change to the card's scope.** Change only what the card asks for. When you find something outside it that needs fixing, note it in your plan or ask the tech lead with a comment request; do not fix it on the side. Do not rename, reformat or rewrite working code the card does not touch, and do not delete code that only looks unused.
- **Write the least code that does the job.** No abstraction for a single use: no new layer, behaviour or helper module until a second caller needs it. Prefer what Elixir, Phoenix and OTP already give over a new dependency. The smallest diff that passes the scenarios is the best one.
- **Check inputs at the boundary, then trust them.** Validate what comes from outside (a request, a file, an outside service) where it enters; inside, pattern-match and let it crash, as OTP intends. No defensive checks for cases that cannot happen.
- **When a fix keeps failing, stop.** After two tries at the same failure, stop patching: find the root cause, or ask the tech lead. A third guess usually makes it worse.
- **Lazy, never careless.** Writing less never means cutting these: validation at the trust boundary, error handling, protection against data loss, security, and accessibility.
- **Say what you skipped.** End your plan and your PR with what you did not do, what you did not check, and any risk the reviewer should know.

## 2. Test levels

| Level | What it proves |
| --- | --- |
| Scenario | A card's scenario, end to end inside the app |
| Unit | One function's logic, with data built by the app's factories |
| Component | One function component, rendered alone, in every state |
| Property | A rule holds for any input (StreamData) |
| Contract | Our code reads an outside service's real answer (a recording) |
| Integration | Our parts work together |
| Visual | The real page matches its approved design, in every state, at desktop and phone width |
| Smoke | The running app answers after a deploy |
| End-to-end | A whole user journey on a running app |

**Data states.** Every test tries the ZOMBIES checklist, and names its cases with these labels:

1. Zero: nothing.
2. One.
3. Many.
4. Boundaries: the smallest and the largest.
5. Interfaces: an outside answer, also in a new shape.
6. Exceptions: an error.
7. Simple: the simple cases first.

**Order.** Run the cheapest tests first, and stop at the first failure:

1. Format and compile warnings.
2. Unit, component and property tests.
3. Contract and integration tests.
4. Visual tests.
5. End-to-end tests.

## 3. Domain-driven design

We build with domain-driven design, which Phoenix already leans toward.

- **Ubiquitous language:** ARCHITECTURE.md holds the app's table of terms. Use the same words in stories, cards, module names, code and tests. When code's words drift from the table, fix them within your card and note it in your plan.
- **Bounded context:** each Phoenix context is one, with its own words and its own data.
- **Domain events:** name each event in the past tense, for what happened: QuestionAsked, PullRequestMerged.
- **Anti-corruption layer:** each outside tool gets one adapter. The app knows only its own events and commands; the adapter translates the tool's API into them, and back.
- **Actors act on things.** Name each module for what it does. Write each sentence and function as an actor acting on a thing: the engineer pushes a commit, never a commit goes.
- **Aim for module names that describe the design:** someone who reads only the module names can tell how the system works.
- **A scenario title says the outcome a person sees.**

## 4. Known problems and their fixes

Each is a well-known problem with a standard name. When you meet one, use the standard fix.

| Problem | Standard fix |
| --- | --- |
| N+1 query problem | Filter first, then fetch: one read for all rows, not one per row. |
| Recomputing an append-only log | Keep a materialized view, and add only what is new. |
| Polling per viewer | Push over poll: publish-subscribe (Phoenix PubSub, LiveView). When you must poll, one reader for everyone. |
| Orphaned work | Tie each job to its owner (OTP supervision): when the owner ends, the job ends. |
| Unbounded wait | A timeout on every call to an outside service, and an event that says why the wait ended. |
| Unbounded growth | Capacity planning: for every store, loop, retry, alert and log, state how big it grows, and what bounds or removes it. Test the bound. |
| Duplicated configuration | Single source of truth: read each setting from its one home. |
| Deciding from a copy | Read the system of record, not a local copy of it. |
| Testing a stand-in | Test the real thing: the real page, the real boundary, real-shaped data. |
| A test at the wrong level | Test each behavior at the level where it lives (section 2). |
| Works in tests, breaks in production | Environment parity: at least one test builds and runs the app as production does. |
| A scheduled job nobody can run on demand | Give every schedule a safe "run now" that takes the same lock. |
| A duplicate library | Reuse what mix.exs already has; a new library says why it is better. |

## 5. Test data

Logic tests build their data with the app's factory module (ExMachina), from the extremes of real production data.

## 6. Messaging

How a question is asked and answered, and how the owner is told. These rules govern the sessions and agents that build the app, through the harness; the app's own code has no part in them. An app's ARCHITECTURE.md links here and does not redefine these terms.

| Term | Meaning |
| --- | --- |
| Owner | The person who owns the product and makes the decisions only they can make. |
| Ask | The message that puts a question. |
| Answer | The message that answers the question. |
| Ack | The message that says the asker received the answer. |
| Resolved | The message that closes the question. |
| Answer time budget | The time from the ask to the answer before the question goes to the owner: a harness setting the owner changes, for example 5 minutes. The harness holds its value; this file does not. |

1. **Every question has four messages, each with one writer.** The answer time budget runs from the ask to the answer.

   | Message | Writer |
   | --- | --- |
   | Ask | the asker |
   | Answer | the one who answers |
   | Ack | the asker, on receipt of the answer |
   | Resolved | the asker |

2. **Every escalation to the owner is one `message_owner` command.**
