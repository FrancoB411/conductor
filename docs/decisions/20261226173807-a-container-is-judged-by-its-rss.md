# A Container Is Judged by Its RSS

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead chose it in
[card 772: Conductor judges a container by the memory that Docker cannot free, instead of warning about its file cache](https://git.dendral.net/dendral/conductor/issues/772).

## Context

Conductor compared the working set of each container with its memory limit. The working set counts file cache, which the
kernel frees when the container needs memory. In the first hour, the TechLead got warnings about three containers that
were in no danger. One had 97% of its limit as working set and 41% as RSS.

## Decision

The container signal is the RSS of the container, in percent of its limit.

Rejected alternatives:

- **A higher budget for small containers.** The working set still says nothing about danger.
- **No warning for the three containers.** Someone must keep that list by hand, and a true shortage of them stays unseen.

## Consequences

- A container that fills its limit with memory that RSS leaves out gives no warning. The module doc of
  `Conductor.Inputs.Sensors.Capacity.Queries` names that memory.
