module

public import Lynx
public import Elixir.Conductor.Laws.Stops

/-!
The lemmas of the laws of the Stops (conductor#491, conductor#492, conductor#512, conductor#516, conductor#531,
conductor#600). Lynx checks this module after it translates
`Conductor.Core.Stops.Known` and `test/laws/support/stops_laws.ex`, and before the laws, whose proofs use these lemmas.

Each namespace names the laws that rest on its lemmas, so `Conductor.Laws.verify/1` names the right laws when a lemma
fails:
- `StopsCommon`: the helpers of the laws module, and what `requires:` accepts. Every law of the Stops.
- `NoStopContradictsAFinishedCommand`, `UnknownFactNeverSaysNothingToWaitOn`, `AnUnreadCardKeepsItsOpenStop`,
  `AnUnreadCardStartsNoStopFromItsFacts`, `NoStateFallsToNoReason`, `ABackgroundJobIsNoPersonsDecision`, `NoCardIsStoppedByARefusalTheEngineerMovedPast`: one
  law each.

Each proof splits the inputs into their values: each Cause by its kind, each Stage, each boolean, and each value of the
Build queue and of the required checks. Then Lean evaluates the translated `Known.cause/2` on each case (`rfl`). It
splits the Build queue and the required checks only for `no-reason`, the one Cause whose result reads them.

`NoStateFallsToNoReason` rests on `Known.named/2`, `Known.ender/2` and `Known.began/2` (conductor#516): it splits each
Cause and each value of `over`, and `began_not_before` proves the start of a Stop for each integer start, by the order
of the integers. It also rests on `Known.waits_on/2` (conductor#531): `waits_on_names_its_check` splits the clauses of
`waits_on/2`, so a Cause of CI comes only from a Check of CI, for every Check and every result. conductor#496 names the waiter of three more Card states, and
times the wait on Conductor's next Command from the Card's newest Command, in `Conductor.Core.Stops`, which reads times
and which Lynx does not translate. `named/2` stays, so the law holds with no new lemma: the property of
`test/laws/stops_laws_test.exs` checks the three states.
-/

@[expose] public section

open Elixir.Conductor.Laws.Stops

namespace StopsCommon

theorem boolean_cases {t : Lynx.Term} (h : Erlang.erlang.«is_boolean/1» t = .ok Lynx.Term.true) :
    t = .atom "true" ∨ t = .atom "false" := by
  cases t <;> simp [Erlang.erlang.«is_boolean/1»] at h ⊢
  rename_i a; by_cases h1 : a = "true" <;> by_cases h2 : a = "false" <;> simp_all

theorem stage_cases {t : Lynx.Term} (h : «stage?/1» t = .ok Lynx.Term.true) :
    t = .atom "nil" ∨ t = .atom "draft" ∨ t = .atom "build" ∨ t = .atom "review" ∨ t = .atom "done" := by
  cases t <;> simp [«stage?/1»] at h ⊢
  rename_i a
  by_cases h1 : a = "nil" <;> by_cases h2 : a = "draft" <;> by_cases h3 : a = "build" <;>
    by_cases h4 : a = "review" <;> simp_all

theorem waiting_cases {t : Lynx.Term} (h : «waiting?/1» t = .ok Lynx.Term.true) :
    t = .atom "true" ∨ t = .atom "false" ∨ t = .atom "unknown" := by
  cases t <;> simp [«waiting?/1», Erlang.erlang.«is_boolean/1», Erlang.erlang.«==/2»] at h ⊢
  rename_i a; by_cases h1 : a = "true" <;> by_cases h2 : a = "false" <;> simp_all

theorem unreported_cases {t : Lynx.Term} (h : «unreported?/1» t = .ok Lynx.Term.true) :
    t = .atom "nil" ∨ t = .atom "unknown" ∨ ∃ entries, t = .map entries := by
  cases t <;> simp [«unreported?/1», Erlang.erlang.«is_map/1»] at h ⊢
  rename_i a; by_cases h1 : a = "nil" <;> simp_all

theorem kind_cases {t : Lynx.Term} (h : «kind?/1» t = .ok Lynx.Term.true) :
    t = .atom "nil" ∨ t = .atom "owner_decision" ∨ t = .atom "guard_refused" ∨ t = .atom "blocked" ∨
    t = .atom "spec_invalid" ∨ t = .atom "pull_request_unlinked" ∨ t = .atom "ci_running" ∨
    t = .atom "ci_failed" ∨ t = .atom "merge_not_run" ∨ t = .atom "merge_waiting" ∨ t = .atom "session_not_ended" ∨
    t = .atom "conductor_error" ∨ t = .atom "engineer_waiting" ∨ t = .atom "engineer_not_started" ∨
    t = .atom "logged_out" ∨ t = .atom "no_reason" := by
  by_cases hn : t = .atom "nil"
  · exact Or.inl hn
  · right
    simp [«kind?/1», Erlang.erlang.«==/2», hn] at h
    unfold «cause_of/1» at h
    split at h <;> simp_all [Erlang.erlang.«/=/2»]

theorem andAlso_true {l r : Except Lynx.Exception Lynx.Term} {b : Bool}
    (h : Lynx.Except.andAlso l r b = .ok Lynx.Term.true) : l = .ok Lynx.Term.true ∧ r = .ok Lynx.Term.true := by
  cases l with
  | error e => simp [Lynx.Except.andAlso, bind, Except.bind] at h
  | ok v =>
    simp only [Lynx.Except.andAlso, bind, Except.bind] at h
    split at h <;> simp_all

/-- The map of `view/5`. -/
def view (stage merged ending waiting unreported : Lynx.Term) : Lynx.Term :=
  .map [(.atom "unreported", unreported), (.atom "waiting?", waiting), (.atom "ending?", ending),
    (.atom "merged?", merged), (.atom "stage", stage)]

/-- What `inputs?/2` accepts: each Cause by its kind, each Stage, and each value of the view's fields. -/
theorem inputs_facts {kind stage merged ending waiting unreported : Lynx.Term}
    (h : «inputs?/2» kind (view stage merged ending waiting unreported) = .ok Lynx.Term.true) :
    «kind?/1» kind = .ok Lynx.Term.true ∧
    (stage = .atom "nil" ∨ stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨
      stage = .atom "done") ∧
    (merged = .atom "true" ∨ merged = .atom "false") ∧ (ending = .atom "true" ∨ ending = .atom "false") ∧
    (waiting = .atom "true" ∨ waiting = .atom "false" ∨ waiting = .atom "unknown") ∧
    (unreported = .atom "nil" ∨ unreported = .atom "unknown" ∨ ∃ entries, unreported = .map entries) := by
  simp [view, «inputs?/2», Lynx.Term.getMapKeys] at h
  obtain ⟨⟨⟨⟨⟨hk, hs⟩, hm⟩, he⟩, hw⟩, hu⟩ := h
  exact ⟨hk, stage_cases hs, boolean_cases hm, boolean_cases he, waiting_cases hw, unreported_cases hu⟩

end StopsCommon

namespace NoStopContradictsAFinishedCommand
open StopsCommon

set_option maxHeartbeats 4000000 in
theorem proof (kind stage merged ending waiting unreported : Lynx.Term)
    (requires : «no_stop_contradicts_a_finished_command:requires/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true) :
    «no_stop_contradicts_a_finished_command:ensures/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true := by
  change «inputs?/2» kind (view stage merged ending waiting unreported) = _ at requires
  obtain ⟨hk, hs, hm, he, hw, hu⟩ := inputs_facts requires
  rcases kind_cases hk with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  rcases hs with rfl | rfl | rfl | rfl | rfl <;> rcases hm with rfl | rfl <;> rcases he with rfl | rfl <;>
  first
    | rfl
    | (rcases hw with rfl | rfl | rfl <;> rcases hu with rfl | rfl | ⟨entries, rfl⟩ <;> rfl)

end NoStopContradictsAFinishedCommand

namespace UnknownFactNeverSaysNothingToWaitOn
open StopsCommon

set_option maxHeartbeats 4000000 in
theorem proof (kind stage merged ending waiting unreported : Lynx.Term)
    (requires : «unknown_fact_never_says_nothing_to_wait_on:requires/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true) :
    «unknown_fact_never_says_nothing_to_wait_on:ensures/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true := by
  change Lynx.Except.andAlso («inputs?/2» kind (view stage merged ending waiting unreported))
    (Lynx.Except.orElse (Erlang.erlang.«==/2» waiting (.atom "unknown"))
      (Erlang.erlang.«==/2» unreported (.atom "unknown"))) true = _ at requires
  obtain ⟨hi, hor⟩ := andAlso_true requires
  obtain ⟨hk, hs, hm, he, hw, hu⟩ := inputs_facts hi
  rcases kind_cases hk with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  rcases hs with rfl | rfl | rfl | rfl | rfl <;> rcases hm with rfl | rfl <;> rcases he with rfl | rfl <;>
  first
    | rfl
    | (rcases hw with rfl | rfl | rfl <;> rcases hu with rfl | rfl | ⟨entries, rfl⟩ <;>
        first | rfl | simp [Erlang.erlang.«==/2»] at hor)

end UnknownFactNeverSaysNothingToWaitOn

namespace AnUnreadCardKeepsItsOpenStop
open StopsCommon

/-- Each Cause by its kind (conductor#542): a view with `over: :not_open` gives `:unknown`, whatever the Stage, the
booleans, the Build queue and the required checks, since the first clause of `Known.cause/2` reads only `over`. -/
theorem proof (kind stage merged ending waiting unreported : Lynx.Term)
    (requires : «an_unread_card_keeps_its_open_stop:requires/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true) :
    «an_unread_card_keeps_its_open_stop:ensures/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true := by
  change «inputs?/2» kind (view stage merged ending waiting unreported) = _ at requires
  obtain ⟨hk, _hs, _hm, _he, _hw, _hu⟩ := inputs_facts requires
  rcases kind_cases hk with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl

end AnUnreadCardKeepsItsOpenStop

namespace AnUnreadCardStartsNoStopFromItsFacts
open StopsCommon

set_option maxHeartbeats 4000000 in
/-- Each Cause of the Card's Facts by its kind, each Stage and each boolean (conductor#600): a view with
`unread?: true` gives `:unknown`, or nil for a merge that Conductor ran in Review, whatever the Build queue and the
required checks. A kind that is no Cause of the Facts breaks `of_facts?/1`. -/
theorem proof (kind stage merged ending waiting unreported : Lynx.Term)
    (requires : «an_unread_card_starts_no_stop_from_its_facts:requires/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true) :
    «an_unread_card_starts_no_stop_from_its_facts:ensures/6» kind stage merged ending waiting unreported =
      .ok Lynx.Term.true := by
  change Lynx.Except.andAlso («inputs?/2» kind (view stage merged ending waiting unreported))
    («of_facts?/1» kind) true = _ at requires
  obtain ⟨hi, hf⟩ := andAlso_true requires
  obtain ⟨hk, hs, hm, he, _hw, _hu⟩ := inputs_facts hi
  rcases kind_cases hk with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  first
    | (simp [«of_facts?/1»] at hf; done)
    | (rcases hs with rfl | rfl | rfl | rfl | rfl <;> rcases hm with rfl | rfl <;> rcases he with rfl | rfl <;> rfl)

end AnUnreadCardStartsNoStopFromItsFacts

namespace NoStateFallsToNoReason
open StopsCommon

theorem integer_or_nil_cases {t : Lynx.Term} (h : «integer_or_nil?/1» t = .ok Lynx.Term.true) :
    t = .atom "nil" ∨ ∃ y, t = .integer y := by
  cases t <;> simp [«integer_or_nil?/1», Erlang.erlang.«==/2», Erlang.erlang.«is_integer/1»,
    Lynx.Except.orElse] at h ⊢
  rename_i a; by_cases h1 : a = "nil" <;> simp_all

/-- A Stop starts no earlier than Conductor's start (conductor#516): for each integer start of the Rules and each
integer or unknown start of Conductor, `Known.began/2` gives a time that `not_before?/2` accepts. -/
theorem began_not_before {start known : Lynx.Term}
    (hs : Erlang.erlang.«is_integer/1» start = .ok Lynx.Term.true)
    (hk : «integer_or_nil?/1» known = .ok Lynx.Term.true) :
    (do
      let b ← Elixir.Conductor.Core.Stops.Known.«began/2» start known
      «not_before?/2» b known) = .ok Lynx.Term.true := by
  cases start <;> simp [Erlang.erlang.«is_integer/1»] at hs
  rename_i x
  rcases integer_or_nil_cases hk with rfl | ⟨y, rfl⟩
  · rfl
  · by_cases h : x < y <;>
      simp [Elixir.Conductor.Core.Stops.Known.«began/2», «not_before?/2», Lynx.Except.guard, h, bind,
        Except.bind, pure, Except.pure] <;> omega

/-- A Stop's Cause matches the Check that stops the walk (conductor#531): for each Check and each result,
`Known.waits_on/2` gives `ci-running` only for `RequiredChecksReported` or `CIEnded`, and `ci-failed` only for
`CIGreen`. Each clause of `waits_on/2` gives its Cause, and its last clause gives `no-reason`, which names no CI. -/
theorem waits_on_names_its_check (check result : Lynx.Term) :
    (do
      let c ← Elixir.Conductor.Core.Stops.Known.«waits_on/2» check result
      «ci_check?/2» check c) = .ok Lynx.Term.true := by
  unfold Elixir.Conductor.Core.Stops.Known.«waits_on/2»
  split <;> first | rfl | decide

/-- Each Cause by its kind and each value of `over`: `Known.named/2` never gives `no-reason`, and `Known.ender/2`
names who ends the Stop; with `began_not_before`, the Stop starts no earlier than Conductor's start; with
`waits_on_names_its_check`, a Cause of CI comes only from a Check of CI. -/
theorem proof (kind over start known check result : Lynx.Term)
    (requires : «no_state_falls_to_no_reason:requires/6» kind over start known check result =
      .ok Lynx.Term.true) :
    «no_state_falls_to_no_reason:ensures/6» kind over start known check result = .ok Lynx.Term.true := by
  change Lynx.Except.andAlso (Lynx.Except.andAlso (Lynx.Except.andAlso (Lynx.Except.andAlso
    (Lynx.Except.andAlso («kind?/1» kind) (Erlang.erlang.«is_boolean/1» over) true)
    (Erlang.erlang.«is_integer/1» start) true) («integer_or_nil?/1» known) true) («check?/1» check) true)
    («result?/1» result) true = _ at requires
  obtain ⟨h5, _hr⟩ := andAlso_true requires
  obtain ⟨h4, _hch⟩ := andAlso_true h5
  obtain ⟨h3, hk⟩ := andAlso_true h4
  obtain ⟨h2, hs⟩ := andAlso_true h3
  obtain ⟨hkind, hb⟩ := andAlso_true h2
  have hc := began_not_before hs hk
  have hw := waits_on_names_its_check check result
  unfold «no_state_falls_to_no_reason:ensures/6»
  rw [hc, hw]
  rcases kind_cases hkind with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  rcases boolean_cases hb with rfl | rfl <;> rfl

end NoStateFallsToNoReason

namespace ABackgroundJobIsNoPersonsDecision
open StopsCommon

/-- Each Cause by its kind, with and with no job: `Known.job/2` gives no person's Cause while a job runs. -/
theorem proof (kind jobs : Lynx.Term)
    (requires : «a_background_job_is_no_persons_decision:requires/2» kind jobs = .ok Lynx.Term.true) :
    «a_background_job_is_no_persons_decision:ensures/2» kind jobs = .ok Lynx.Term.true := by
  change Lynx.Except.andAlso («kind?/1» kind) (Erlang.erlang.«is_boolean/1» jobs) true = _ at requires
  obtain ⟨hk, hb⟩ := andAlso_true requires
  rcases kind_cases hk with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;>
  rcases boolean_cases hb with rfl | rfl <;> rfl

end ABackgroundJobIsNoPersonsDecision

namespace NoCardIsStoppedByARefusalTheEngineerMovedPast
open StopsCommon

theorem stuck_cases {t : Lynx.Term} (h : «stuck?/1» t = .ok Lynx.Term.true) :
    t = .atom "nil" ∨ t = .atom "newest" ∨ t = .atom "turn_ended" := by
  cases t <;> simp [«stuck?/1»] at h ⊢
  rename_i a
  by_cases h1 : a = "nil" <;> by_cases h2 : a = "newest" <;> simp_all

theorem hook_kind_cases {t : Lynx.Term} (h : «hook_kind?/1» t = .ok Lynx.Term.true) :
    t = .atom "refusal" ∨ t = .atom "turn_end" ∨ t = .atom "idle_notice" ∨ t = .atom "other" := by
  cases t <;> simp [«hook_kind?/1»] at h ⊢
  rename_i a
  by_cases h1 : a = "refusal" <;> by_cases h2 : a = "turn_end" <;> by_cases h3 : a = "idle_notice" <;> simp_all

/-- How the Engineer is stuck, and each kind of its next hook: each hook that moves past the refusal leaves the
Engineer stuck on none. -/
theorem proof (stuck kind : Lynx.Term)
    (requires : «no_card_is_stopped_by_a_refusal_the_engineer_moved_past:requires/2» stuck kind =
      .ok Lynx.Term.true) :
    «no_card_is_stopped_by_a_refusal_the_engineer_moved_past:ensures/2» stuck kind = .ok Lynx.Term.true := by
  change Lynx.Except.andAlso (Lynx.Except.andAlso («stuck?/1» stuck) («hook_kind?/1» kind) true)
    («moves_past?/2» stuck kind) true = _ at requires
  obtain ⟨hl, hm⟩ := andAlso_true requires
  obtain ⟨hs, hk⟩ := andAlso_true hl
  rcases stuck_cases hs with rfl | rfl | rfl <;> rcases hook_kind_cases hk with rfl | rfl | rfl | rfl <;>
  first | rfl | simp [«moves_past?/2»] at hm

end NoCardIsStoppedByARefusalTheEngineerMovedPast
