# A CI Job Skips Inputs That Passed

**Date:** Sat 2026-12-26

**Status:** accepted. The TechLead chose the record for each job and hash, and accepted the shared cache, in
[card 776: A CI job ends at once when its exact inputs already passed, instead of checking the same code again](https://git.dendral.net/dendral/conductor/issues/776).

## Context

Each push ran each job of PR QA again, also when nothing that the job reads had changed. In one week at least 20 of the
86 runs of `law-mutants` had the inputs of an earlier green run. Each took 13 to 17 minutes of a CI place.

## Decision

1. **A green job keeps a record of its inputs in the CI cache.** A later run of the job with the same inputs passes and
   does no work. `scripts/job_inputs.exs` says what the inputs are.
2. **Four jobs can skip:** `law-mutants`, `laws`, `e2e-1` and `e2e-2`. `suite` reads guides and compares with master.
   `checks` reads Cards from Gitea and compares with master.
3. **The nightly run looks for no record.** So it finds a wrong skip within a day.
4. **All branches share the records.** The cache of the CI runner v1.0.8 looks up an entry by repo, key and version only.
   So a pull request can write a record that another one reads. Each job already restores `deps` and `_build` from this
   cache, so no new writer appears.

Rejected alternatives:

- **Compare with the last green commit of the pull request.** Each job would read Gitea, and a branch update changes the
  base.
- **A shorter list of inputs for each job.** Only 11 of 99 merges touched no input of `laws`, and a wrong list hides a bug.
- **Upgrade the CI runner first.** A newer runner keeps the entries of each branch apart. That upgrade is a Card of
  the repo that runs the CI runner, and it does not hold this one up.

## Consequences

- The cache deletes a record 7 days after its last use, and at most 30 days after the job wrote it. Then the job runs
  once more.
- A change of `pr-qa.yml` changes the inputs of all four jobs, so each runs again.
