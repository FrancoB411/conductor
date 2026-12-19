# Group X of the audit of 2026-12-18: dead code and dead data.
# Evidence paths are relative to conductor master bcfea85b, unless a line says otherwise.
# Card tags name the Cards on Sat 2026-12-19.
# Each claim of this group names the shape of the code or the data. No person sees a harm, so the group has no Scenario.

Feature: Conductor keeps no code or data that nothing reads
  As the Owner
  So that each reader of the code reads only parts that work
  I want the Engineers to delete each part that no code reads

# Code/technical:
# X1 (AC F10; lib/conductor/core/stops.ex:636-638; conductor#528, conductor#530): Stops write engineer and last_hook, and nothing reads them.
#   Test: a migration test fails when the stops table has the column engineer or last_hook.
# X2 (AC F10; priv/repo/migrations/20261217225814_add_refused_to_session_states.exs; conductor#530): the refusals table and session_states.prompted_at wait for a Contract Card.
#   Test: a migration test fails when the database has the table refusals or the column prompted_at.
# X3 (AC F10; lib/mix/tasks/conductor.repair_links.ex; conductor.prune_branches.ex; lib/conductor/branch_cleanup.ex; conductor#528): two one-time Mix tasks and BranchCleanup stay in the code.
#   Test: the architecture test of guides/architecture/modules.md:150 fails when a Mix task calls GitHost.
# X4 (AC F6, F10; lib/conductor/core/stops.ex:115; conductor#536, conductor#531): the Cause no-reason stays in the list of Causes.
#   Test: a law test fails when a Card state gives the Cause no-reason.
# X5 (AC F10; lib/conductor/runtime/state_keeper/grants.ex:37; conductor#591; Owner question of conductor#528): Grants writes grant_uses, and nothing reads or removes it.
#   Test: the bound test test/architecture/stores_declare_bounds_test.exs fails when the grant_uses module names no remover.
