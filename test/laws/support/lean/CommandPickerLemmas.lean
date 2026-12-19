module

public import Lynx
public import Elixir.Conductor.Laws.CommandPicker

/-!
The lemmas of the CommandPicker's laws (conductor#64). Lynx checks this module after it translates the CommandPicker
and `test/laws/support/command_picker_laws.ex`, and before the laws, whose proofs use these lemmas.

Each namespace names the laws that rest on its lemmas, so `Conductor.Laws.verify/1` names the right laws when a
lemma fails:
- `Common`: Lynx terms and the helpers of the laws module; no CommandPicker function. Every law.
- `Picker`: CommandPicker functions that several laws read. Every law.
- `MergeOnlyInReviewAtHead`, `AtMostOneCommandOfEachKind`, `MoveCarriesItsColumn`, `LaterFollowsTheStageOrder`
  (conductor#525), `RunAgainRunsTheFix` (conductor#473): one law each. `AtMostOneCommandOfEachKind` also holds the
  proof of its law for the Build queue, `at_most_one_command_of_each_kind_per_repo` (conductor#548).

Most proofs evaluate the translated code with `simp` after a case split on the inputs: the four Stages, the shape of
the failed commits, and whether a fingerprint is `nil` or a binary.
-/

@[expose] public section

open Elixir.Conductor.Laws.CommandPicker (
  «event/4» «pull_request/4» «binaries?/1» «stage?/1» «nil_or_binary?/1» «no_merge?/1» «unique_kinds?/1»
  «kind_in?/2» «merge?/3» «merges_right?/5» «names?/4»
  «merge_only_in_review_at_head:requires/7» «merge_only_in_review_at_head:ensures/7»
  «at_most_one_command_of_each_kind:requires/7» «at_most_one_command_of_each_kind:ensures/7»
  «at_most_one_command_of_each_kind_per_repo:requires/4» «at_most_one_command_of_each_kind_per_repo:ensures/4»
  «list?/1» «updates_of/1» «turns?/2» «head_first?/4»
  «move_carries_its_column:requires/3» «move_carries_its_column:ensures/3» «moves_carry?/2»
  «later_follows_the_stage_order:requires/2» «later_follows_the_stage_order:ensures/2» «place/1»
  «run_again_runs_the_fix:requires/7» «run_again_runs_the_fix:ensures/7» «stops?/2» «fix_commands/1» «runs?/2»
  «replaced?/1»)
open Elixir.Conductor.Core.CommandPicker (
  «pick/1» «fix/1» «fresh_start/1» «move/1» «later?/2» «stage_rank/1» «column_rank/1» «update/1» «admit/1»
  «starts/2» «updates/1» «review/3» «master/1»)

namespace Common

/-- The Event map of laws 1 and 2, as `pull_request(event(...), ...)` returns it: `maps:update/3` puts each new
pair in front of the old one. -/
def ev (card stage fix fp column head failed : Lynx.Term) : Lynx.Term :=
  .map [(.atom "failed_commits", failed), (.atom "head", head), (.atom "column", column),
    (.atom "fingerprint", fp), (.atom "fix", fix), (.atom "stage", stage), (.atom "card", card),
    (.atom "scenarios", .atom "nil"), (.atom "listed", .nil), (.atom "head", .atom "nil"),
    (.atom "feature", .atom "nil"), (.atom "failed_commits", .nil), (.atom "epic", .atom "nil"),
    (.atom "column", .atom "nil"), (.atom "card_text", .atom "nil"), (.atom "behind", .atom "nil"),
    (.atom "__struct__", .atom "Elixir.Conductor.Core.Events.CardChanged")]

/-- A Command whose `command` key is `name`. -/
def kind (x : Lynx.Term) (name : String) : Prop :=
  Lynx.Term.getMapKeys [.atom "command"] x = [.atom name]

theorem ev_struct (card stage fix fp column head failed : Lynx.Term) :
    Lynx.Term.getMapKeys [.atom "__struct__"] (ev card stage fix fp column head failed) =
      [.atom "Elixir.Conductor.Core.Events.CardChanged"] := by
  simp [ev, Lynx.Term.getMapKeys]

/-- The Event of laws 1 and 2 is `ev`. -/
theorem law_event (card stage fix fp column head failed : Lynx.Term)
    (k : Lynx.Term → Except Lynx.Exception Lynx.Term) :
    (do
      let e ← «event/4» card stage fix fp
      let e ← «pull_request/4» e column head failed
      k e) = k (ev card stage fix fp column head failed) := by
  have h : («event/4» card stage fix fp >>= fun e => «pull_request/4» e column head failed) =
      .ok (ev card stage fix fp column head failed) := by
    simp [«event/4», «pull_request/4», Erlang.maps.«update/3», ev, Erlang.erlang.«is_map/1»]
  simp only [«event/4»] at h ⊢
  simp only [pure, Except.pure, bind, Except.bind] at h ⊢
  rw [h]

theorem andAlso_true {l r : Except Lynx.Exception Lynx.Term} {b : Bool}
    (h : Lynx.Except.andAlso l r b = .ok Lynx.Term.true) : l = .ok Lynx.Term.true ∧ r = .ok Lynx.Term.true := by
  cases l with
  | error e => simp [Lynx.Except.andAlso, bind, Except.bind] at h
  | ok v =>
    simp only [Lynx.Except.andAlso, bind, Except.bind] at h
    split at h <;> simp_all

/-- A binary, as `is_binary/1` accepts it: a whole number of bytes. -/
theorem binary_cases {t : Lynx.Term} (h : Erlang.erlang.«is_binary/1» t = .ok Lynx.Term.true) :
    ∃ bytes, t = .bitstring bytes 0 (Lynx.Term.Bitstring.valid_aligned bytes) := by
  cases t <;> simp [Erlang.erlang.«is_binary/1»] at h
  rename_i bytes last v
  rcases last with ⟨_ | n, hn⟩
  · exact ⟨bytes, rfl⟩
  · simp at h

theorem aligned (bytes : ByteArray) : (if bytes = ByteArray.empty then 0 else bytes.size * 8) % 8 = 0 := by
  split <;> simp

/-- `/=/2` of two atoms: `false` when they are the same atom. -/
theorem neq_atom (a b : String) :
    Erlang.erlang.«/=/2» (.atom a) (.atom b) = .ok (if a = b then Lynx.Term.false else Lynx.Term.true) := by
  by_cases h : a = b <;> simp [Erlang.erlang.«/=/2», h]

theorem atom_cases {t : Lynx.Term} (h : Erlang.erlang.«is_atom/1» t = .ok Lynx.Term.true) : ∃ a, t = .atom a := by
  cases t <;> simp [Erlang.erlang.«is_atom/1»] at h ⊢

theorem boolean_cases {t : Lynx.Term} (h : Erlang.erlang.«is_boolean/1» t = .ok Lynx.Term.true) :
    t = .atom "true" ∨ t = .atom "false" := by
  cases t <;> simp [Erlang.erlang.«is_boolean/1»] at h ⊢
  rename_i a; by_cases h1 : a = "true" <;> by_cases h2 : a = "false" <;> simp_all

theorem stage_cases (stage : Lynx.Term) (h : «stage?/1» stage = .ok Lynx.Term.true) :
    stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done" := by
  cases stage <;> simp [«stage?/1»] at h ⊢
  rename_i a
  by_cases h1 : a = "draft" <;> by_cases h2 : a = "build" <;> by_cases h3 : a = "review" <;> simp_all

theorem nil_or_binary {t : Lynx.Term} (h : «nil_or_binary?/1» t = .ok Lynx.Term.true) :
    t = .atom "nil" ∨ Erlang.erlang.«is_binary/1» t = .ok Lynx.Term.true := by
  unfold «nil_or_binary?/1» at h
  by_cases hn : t = .atom "nil"
  · exact Or.inl hn
  · right
    cases t <;> simp_all [Lynx.Except.orElse, Erlang.erlang.«==/2», Erlang.erlang.«is_binary/1», bind, Except.bind]

theorem binaries_cons {x t : Lynx.Term} (h : «binaries?/1» (.cons x t) = .ok Lynx.Term.true) :
    Erlang.erlang.«is_binary/1» x = .ok Lynx.Term.true ∧ «binaries?/1» t = .ok Lynx.Term.true := by
  rw [«binaries?/1»] at h
  cases hx : Erlang.erlang.«is_binary/1» x <;> simp_all [Lynx.Except.andAlso, bind, Except.bind]
  rename_i v; split at h <;> simp_all

theorem binaries_length (t : Lynx.Term) (h : «binaries?/1» t = .ok Lynx.Term.true) :
    ∃ n : Int, Erlang.erlang.«length/1» t = .ok (.integer n) ∧ 0 ≤ n := by
  induction t with
  | nil => exact ⟨0, rfl, Int.le_refl 0⟩
  | cons x xs _ ih =>
    obtain ⟨n, hn, h0⟩ := ih (binaries_cons h).2
    exact ⟨n + 1, by simp [Erlang.erlang.«length/1», hn], by omega⟩
  | _ => simp [«binaries?/1»] at h

/-- `List.last/2` of a list of binaries gives its default for the empty list, and a binary otherwise. The second part
states the same for each list one element longer, which the clause for three or more elements needs. -/
theorem last_binary (t : Lynx.Term) (h : «binaries?/1» t = .ok Lynx.Term.true) :
    (∀ d, ∃ b, Elixir.List.«last/2» t d = .ok b ∧ (t = .nil ∨ Erlang.erlang.«is_binary/1» b = .ok Lynx.Term.true)) ∧
    (∀ x d, Erlang.erlang.«is_binary/1» x = .ok Lynx.Term.true →
      ∃ b, Elixir.List.«last/2» (.cons x t) d = .ok b ∧ Erlang.erlang.«is_binary/1» b = .ok Lynx.Term.true) := by
  induction t with
  | nil => exact ⟨fun d => ⟨d, rfl, Or.inl rfl⟩, fun x d hx => ⟨x, rfl, hx⟩⟩
  | cons y u _ ih =>
    obtain ⟨hy, hu⟩ := binaries_cons h
    obtain ⟨ih1, ih2⟩ := ih hu
    refine ⟨fun d => ?_, fun x d _ => ?_⟩
    · obtain ⟨b, hb, hbin⟩ := ih2 y d hy
      exact ⟨b, hb, Or.inr hbin⟩
    · cases u with
      | nil => exact ⟨y, rfl, hy⟩
      | cons z w =>
        obtain ⟨b, hb, hbin⟩ := ih1 d
        refine ⟨b, hb, ?_⟩
        rcases hbin with h0 | h0
        · cases h0
        · exact h0
      | _ => simp [«binaries?/1»] at hu
  | _ => simp [«binaries?/1»] at h

/-- What the `requires:` of laws 1 and 2 gives. -/
theorem event_facts {card stage fix fp column head failed : Lynx.Term}
    (h : Lynx.Except.andAlso (Elixir.Conductor.Laws.CommandPicker.«event?/4» card stage fix fp)
      (Elixir.Conductor.Laws.CommandPicker.«pull_request?/3» column head failed) true = .ok Lynx.Term.true) :
    Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true ∧
    (stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done") ∧
    (∃ a, fix = .atom a) ∧
    (fp = .atom "nil" ∨ Erlang.erlang.«is_binary/1» fp = .ok Lynx.Term.true) ∧
    «binaries?/1» failed = .ok Lynx.Term.true := by
  obtain ⟨he, hp⟩ := andAlso_true h
  obtain ⟨he, hfp⟩ := andAlso_true he
  obtain ⟨he, hfix⟩ := andAlso_true he
  obtain ⟨hc, hs⟩ := andAlso_true he
  exact ⟨hc, stage_cases stage hs, atom_cases hfix, nil_or_binary hfp, (andAlso_true hp).2⟩

/-- What the `requires:` of laws 1 and 2 gives of the newest commit: nil or a binary. The fix Commands that name a
commit read it from the Event's `head` (conductor#574). -/
theorem head_fact {card stage fix fp column head failed : Lynx.Term}
    (h : Lynx.Except.andAlso (Elixir.Conductor.Laws.CommandPicker.«event?/4» card stage fix fp)
      (Elixir.Conductor.Laws.CommandPicker.«pull_request?/3» column head failed) true = .ok Lynx.Term.true) :
    head = .atom "nil" ∨ Erlang.erlang.«is_binary/1» head = .ok Lynx.Term.true :=
  nil_or_binary (andAlso_true (andAlso_true (andAlso_true h).2).1).2

end Common

namespace Picker
open Common

theorem stage_rank_cases (s : Lynx.Term) :
    («stage_rank/1» s = .ok (.atom "nil")) ∨ ∃ n : Int, «stage_rank/1» s = .ok (.integer n) := by
  unfold «stage_rank/1»; split <;> simp

theorem column_rank_cases (c : Lynx.Term) :
    («column_rank/1» c = .ok (.atom "nil")) ∨ ∃ n : Int, «column_rank/1» c = .ok (.integer n) := by
  unfold «column_rank/1»; split <;> simp

/-- `later?/2` gives `true` or `false` for every Stage and column. -/
theorem later_bool (s c : Lynx.Term) :
    «later?/2» s c = .ok Lynx.Term.true ∨ «later?/2» s c = .ok Lynx.Term.false := by
  unfold «later?/2»
  rcases stage_rank_cases s with h1 | ⟨n, h1⟩ <;> rcases column_rank_cases c with h2 | ⟨m, h2⟩ <;>
    simp [h1, h2, Erlang.erlang.«is_integer/1»]
  omega

/-- `pick/1` of an Event: the fix Command, the Fresh Start and the move, in this order. It starts no Engineer:
`admit/1` does (conductor#203). -/
theorem pick_ev (E : Lynx.Term)
    (hE : Lynx.Term.getMapKeys [.atom "__struct__"] E = [.atom "Elixir.Conductor.Core.Events.CardChanged"]) :
    «pick/1» E = (do
      let f ← «fix/1» E
      let r ← «fresh_start/1» E
      let mv ← «move/1» E
      let x ← Erlang.erlang.«++/2» r mv
      Erlang.erlang.«++/2» f x) := by
  unfold «pick/1»
  simp only [hE]

/-- The text ":" of the move's fingerprint as one integer segment is a bitstring. -/
theorem colon_text : ∃ bytes last valid,
    Lynx.Term.Bitstring.integerSegment (.integer 58) (.integer 8) 1 false = .ok (.bitstring bytes last valid) :=
  ⟨_, _, _, rfl⟩

/-- The text ":fresh-start:" as one integer segment is a bitstring. -/
theorem fresh_start_text : ∃ bytes last valid,
    Lynx.Term.Bitstring.integerSegment (.integer 4626939193460441966569743086650) (.integer 104) 1 false =
      .ok (.bitstring bytes last valid) := ⟨_, _, _, rfl⟩

/-- `fresh_start/1` gives no Command when the fix is the Fresh Start of a failed code review (conductor#165). -/
theorem fresh_fix (card stage fp column head failed : Lynx.Term)
    (hs : stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done")
    (hb : «binaries?/1» failed = .ok Lynx.Term.true) :
    «fresh_start/1» (ev card stage (.atom "fresh_start") fp column head failed) = .ok .nil := by
  cases failed with
  | cons a r =>
    cases r with
    | cons b w =>
      have hw := (binaries_cons (binaries_cons hb).2).2
      obtain ⟨lb, hlb, hlbin⟩ := (last_binary w hw).2 b (.atom "nil") (binaries_cons (binaries_cons hb).2).1
      have hlast : Elixir.List.«last/1» (.cons a (.cons b w)) = .ok lb := hlb
      rcases hs with rfl | rfl | rfl | rfl <;>
      simp [«fresh_start/1», ev, Lynx.Term.getMapKeys, hlast, neq_atom]
    | _ => rcases hs with rfl | rfl | rfl | rfl <;> simp [«fresh_start/1», ev, Lynx.Term.getMapKeys]
  | _ => rcases hs with rfl | rfl | rfl | rfl <;> simp [«fresh_start/1», ev, Lynx.Term.getMapKeys]

/-- `fresh_start/1` gives no Command, or one Fresh Start. -/
theorem fresh_cases (card stage fix fp column head failed : Lynx.Term)
    (hc : Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true)
    (hs : stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done")
    (hb : «binaries?/1» failed = .ok Lynx.Term.true) (hfix : ∃ a, fix = .atom a) :
    «fresh_start/1» (ev card stage fix fp column head failed) = .ok .nil ∨
    (∃ x, «fresh_start/1» (ev card stage fix fp column head failed) = .ok (.list [x]) ∧ kind x "fresh_start") := by
  obtain ⟨bytes, rfl⟩ := binary_cases hc
  cases failed with
  | cons a r =>
    cases r with
    | cons b w =>
      have hw := (binaries_cons (binaries_cons hb).2).2
      obtain ⟨lb, hlb, hlbin⟩ := (last_binary w hw).2 b (.atom "nil") (binaries_cons (binaries_cons hb).2).1
      obtain ⟨lbytes, rfl⟩ := binary_cases hlbin
      have hlast : Elixir.List.«last/1» (.cons a (.cons b w)) =
          .ok (.bitstring lbytes 0 (Lynx.Term.Bitstring.valid_aligned lbytes)) := hlb
      obtain ⟨tbytes, tlast, tvalid, htext⟩ := fresh_start_text
      obtain ⟨a, rfl⟩ := hfix
      by_cases ha : a = "fresh_start" <;>
      rcases hs with rfl | rfl | rfl | rfl <;>
      simp [«fresh_start/1», ev, Lynx.Term.getMapKeys, hlast, kind, aligned, htext, neq_atom, ha,
        Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
        Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
    | _ => rcases hs with rfl | rfl | rfl | rfl <;> simp [«fresh_start/1», ev, Lynx.Term.getMapKeys]
  | _ => rcases hs with rfl | rfl | rfl | rfl <;> simp [«fresh_start/1», ev, Lynx.Term.getMapKeys]

/-- `fresh_start/1` gives no Command while CI failed on fewer than two commits. -/
theorem fresh_short (card stage fix fp column head failed : Lynx.Term) (n : Int)
    (hs : stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done")
    (hb : «binaries?/1» failed = .ok Lynx.Term.true)
    (hn : Erlang.erlang.«length/1» failed = .ok (.integer n)) (hlt : n < 2) :
    «fresh_start/1» (ev card stage fix fp column head failed) = .ok .nil := by
  cases failed with
  | cons a r =>
    cases r with
    | cons b w =>
      exfalso
      obtain ⟨k, hk, hk0⟩ := binaries_length w (binaries_cons (binaries_cons hb).2).2
      simp [Erlang.erlang.«length/1», hk] at hn
      omega
    | _ => rcases hs with rfl | rfl | rfl | rfl <;> simp [«fresh_start/1», ev, Lynx.Term.getMapKeys]
  | _ => rcases hs with rfl | rfl | rfl | rfl <;> simp [«fresh_start/1», ev, Lynx.Term.getMapKeys]

/-- `move/1` gives no Command, or one move. -/
theorem move_cases (card stage fix fp column head failed : Lynx.Term)
    (hc : Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true)
    (hs : stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done") :
    «move/1» (ev card stage fix fp column head failed) = .ok .nil ∨
    (∃ x, «move/1» (ev card stage fix fp column head failed) = .ok (.list [x]) ∧ kind x "move_card") := by
  obtain ⟨bytes, rfl⟩ := binary_cases hc
  rcases later_bool stage column with hl | hl <;>
  rcases hs with rfl | rfl | rfl | rfl <;>
  simp [«move/1», ev, Lynx.Term.getMapKeys, hl, kind, aligned, Erlang.erlang.«atom_to_binary/1»,
    Erlang.erlang.«atom_to_binary/2», Elixir.Conductor.Core.CommandPicker.«column_of/1»,
    Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append, Lynx.Term.Bitstring.integerSegment,
    Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]

end Picker

namespace MergeOnlyInReviewAtHead
open Common Picker

/-- The merge of `card` at `head`, with the fingerprint `fp`, as `fix/1` gives it. -/
def mergeCmd (card fp head : Lynx.Term) : Lynx.Term :=
  .map [(.atom "fix", .atom "true"), (.atom "head", head), (.atom "fingerprint", fp), (.atom "card", card),
    (.atom "command", .atom "merge_pull_request")]

/-- `merge?/3` of the law is false for any fix but the merge. -/
theorem merge_other (stage fp : Lynx.Term) (a : String) (h : ¬a = "merge_pull_request") :
    «merge?/3» stage (.atom a) fp = .ok Lynx.Term.false := by
  unfold «merge?/3»; split <;> simp_all <;> rfl

set_option maxHeartbeats 800000 in
/-- `fix/1` gives the merge of the Event's Card, fingerprint and head when `merge?/3` of the law is true, and else no
Command, or one that is not the merge. -/
theorem fix_cases (card stage fp column head failed : Lynx.Term) (a : String)
    (hc : Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true)
    (hs : stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done")
    (hfp : fp = .atom "nil" ∨ Erlang.erlang.«is_binary/1» fp = .ok Lynx.Term.true)
    (hlen : ∃ n : Int, Erlang.erlang.«length/1» failed = .ok (.integer n))
    (hh : head = .atom "nil" ∨ Erlang.erlang.«is_binary/1» head = .ok Lynx.Term.true) :
    («merge?/3» stage (.atom a) fp = .ok Lynx.Term.true ∧
      «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [mergeCmd card fp head])) ∨
    («merge?/3» stage (.atom a) fp = .ok Lynx.Term.false ∧
      («fix/1» (ev card stage (.atom a) fp column head failed) = .ok .nil ∨
      (∃ x, «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [x]) ∧
        (kind x "tell_engineer" ∨ kind x "review_code" ∨ kind x "fresh_start" ∨ kind x "find_shortcuts" ∨
          kind x "notify_engineer")))) := by
  obtain ⟨n, hn⟩ := hlen
  obtain ⟨cbytes, rfl⟩ := binary_cases hc
  rcases hh with rfl | hh <;> (try obtain ⟨hbytes, rfl⟩ := binary_cases hh) <;>
  (
    -- The two Commands of the code review (conductor#165) first: each reads the Stage.
    by_cases h5 : a = "review_code"
    · subst h5
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;> simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;> simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys, kind]
    -- The search for the shortcut tags that a Card fixes (conductor#198) reads the Stage too.
    by_cases h7 : a = "find_shortcuts"
    · subst h7
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;> simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;> simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys, kind]
    by_cases h6 : a = "fresh_start"
    · subst h6
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;> simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;>
        simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys, kind, aligned,
          Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
          Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
    -- The notice of a stale Epic test (conductor#201) reads the Stage too.
    by_cases h8 : a = "notify_engineer"
    · subst h8
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;> simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;> by_cases h4 : n < 2 <;>
        simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys, kind, aligned, h4, hn,
          Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
          Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
    -- The merge reads the Stage: in Review with a fingerprint, `fix/1` gives it, and `merge?/3` is true.
    by_cases h2 : a = "merge_pull_request"
    · subst h2
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», «merge?/3», mergeCmd, ev, Lynx.Term.getMapKeys]
    rcases hfp with rfl | hfp
    · by_cases h3 : a = "tell_engineer" <;>
        simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», merge_other, ev, Lynx.Term.getMapKeys, h2, h3, h5, h6, h7, h8]
    · obtain ⟨bytes, rfl⟩ := binary_cases hfp
      by_cases h3 : a = "tell_engineer" <;> by_cases h4 : n < 2 <;>
        simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», merge_other, ev, Lynx.Term.getMapKeys, kind, h2, h3, h4, h5, h6, h7, h8, hn])

theorem no_merge_nil : «no_merge?/1» .nil = .ok Lynx.Term.true := rfl

theorem no_merge_cons (x r : Lynx.Term) :
    «no_merge?/1» (.cons x r) =
      match Lynx.Term.getMapKeys [.atom "command"] x with
      | [.atom "merge_pull_request"] => .ok Lynx.Term.false
      | _ => «no_merge?/1» r := by
  conv => lhs; unfold «no_merge?/1»
  split <;> simp_all <;> rfl

theorem merges_right_nil (m c f h : Lynx.Term) :
    «merges_right?/5» .nil m c f h = Erlang.erlang.«not/1» m := by
  unfold «merges_right?/5»; rfl

theorem merges_right_cons (x r m c f h : Lynx.Term) :
    «merges_right?/5» (.cons x r) m c f h =
      match Lynx.Term.getMapKeys [.atom "command"] x with
      | [.atom "merge_pull_request"] =>
        Lynx.Except.andAlso (Lynx.Except.andAlso (pure m) («names?/4» x c f h) true) («no_merge?/1» r) true
      | _ => «merges_right?/5» r m c f h := by
  conv => lhs; unfold «merges_right?/5»
  split <;> simp_all <;> rfl

/-- The merge that `fix/1` gives names the Event's Card, fingerprint and head. -/
theorem names_merge (c f h : Lynx.Term) : «names?/4» (mergeCmd c f h) c f h = .ok Lynx.Term.true := by
  simp [«names?/4», mergeCmd, Lynx.Term.getMapKeys, Erlang.erlang.«and/2»]

theorem proof (card stage fix fp column head failed : Lynx.Term)
    (requires : «merge_only_in_review_at_head:requires/7» card stage fix fp column head failed = .ok Lynx.Term.true) :
    «merge_only_in_review_at_head:ensures/7» card stage fix fp column head failed = .ok Lynx.Term.true := by
  obtain ⟨hc, hs, ⟨a, rfl⟩, hfp, hb⟩ := event_facts requires
  obtain ⟨n, hn, _⟩ := binaries_length failed hb
  have hf := fix_cases card stage fp column head failed a hc hs hfp ⟨n, hn⟩ (head_fact requires)
  have hr := fresh_cases card stage (.atom a) fp column head failed hc hs hb ⟨a, rfl⟩
  have hm := move_cases card stage (.atom a) fp column head failed hc hs
  have hE := ev_struct card stage (.atom a) fp column head failed
  have hnames := names_merge card fp head
  have hkm : kind (mergeCmd card fp head) "merge_pull_request" := by
    simp [kind, mergeCmd, Lynx.Term.getMapKeys]
  rw [«merge_only_in_review_at_head:ensures/7», law_event, pick_ev _ hE]
  generalize ev card stage (.atom a) fp column head failed = E at *
  generalize mergeCmd card fp head = M at *
  rcases hf with ⟨hg, hf⟩ | ⟨hg, hf | ⟨x, hf, hx | hx | hx | hx | hx⟩⟩
  all_goals
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
    simp [hf, hr, hm, hg, Erlang.erlang.«++/2»] <;>
    (try simp only [kind] at *) <;>
    simp [merges_right_nil, merges_right_cons, no_merge_nil, no_merge_cons, Erlang.erlang.«not/1»,
      Lynx.Except.andAlso, *]

end MergeOnlyInReviewAtHead

namespace AtMostOneCommandOfEachKind
open Common Picker

set_option maxHeartbeats 800000 in
/-- `fix/1` gives no Command, or one Command: the tell, while CI failed on fewer than two commits; the merge or the
code review or the search for shortcut tags (conductor#198), for a Card in Review, and the code review in Build too
(conductor#473); the notice of a stale Epic test
(conductor#201); or the Fresh Start of a failed code review, whose fix names it (conductor#165). Each clause of
`fix/1` adds to the cases that `simp` evaluates, so the proof needs more than the default heartbeats. -/
theorem fix_cases (card stage fp column head failed : Lynx.Term) (a : String) (n : Int)
    (hc : Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true)
    (hs : stage = .atom "draft" ∨ stage = .atom "build" ∨ stage = .atom "review" ∨ stage = .atom "done")
    (hfp : fp = .atom "nil" ∨ Erlang.erlang.«is_binary/1» fp = .ok Lynx.Term.true)
    (hn : Erlang.erlang.«length/1» failed = .ok (.integer n))
    (hh : head = .atom "nil" ∨ Erlang.erlang.«is_binary/1» head = .ok Lynx.Term.true) :
    «fix/1» (ev card stage (.atom a) fp column head failed) = .ok .nil ∨
    (∃ x, «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [x]) ∧
      kind x "tell_engineer" ∧ n < 2) ∨
    (∃ x, «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [x]) ∧
      kind x "notify_engineer" ∧ n < 2) ∨
    (∃ x, «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [x]) ∧
      (kind x "merge_pull_request" ∨ kind x "review_code" ∨ kind x "find_shortcuts") ∧
        (stage = .atom "review" ∨ stage = .atom "build")) ∨
    (∃ x, «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [x]) ∧
      kind x "fresh_start" ∧ a = "fresh_start") := by
  obtain ⟨cbytes, rfl⟩ := binary_cases hc
  rcases hh with rfl | hh <;> (try obtain ⟨hbytes, rfl⟩ := binary_cases hh) <;>
  (
    -- The merge and the two Commands of the code review read the Stage, so only they split on the Stage.
    by_cases h5 : a = "review_code"
    · subst h5
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind]
    by_cases h7 : a = "find_shortcuts"
    · subst h7
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind]
    by_cases h6 : a = "fresh_start"
    · subst h6
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind, aligned,
            Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
            Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
    by_cases h8 : a = "notify_engineer"
    · subst h8
      rcases hfp with rfl | hfp
      · rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys]
      · obtain ⟨bytes, rfl⟩ := binary_cases hfp
        rcases hs with rfl | rfl | rfl | rfl <;> by_cases h4 : n < 2 <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind, aligned, h4, hn,
            Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
            Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
    rcases hfp with rfl | hfp
    · by_cases h2 : a = "merge_pull_request"
      · subst h2
        rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys]
      · by_cases h3 : a = "tell_engineer" <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, h2, h3, h5, h6, h7, h8]
    · obtain ⟨bytes, rfl⟩ := binary_cases hfp
      by_cases h2 : a = "merge_pull_request"
      · subst h2
        rcases hs with rfl | rfl | rfl | rfl <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind]
      · by_cases h3 : a = "tell_engineer" <;> by_cases h4 : n < 2 <;>
          simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind, h2, h3, h4, h5, h6, h7, h8, hn])

theorem kind_in_nil (k : Lynx.Term) : «kind_in?/2» k .nil = .ok Lynx.Term.false := rfl

theorem kind_in_cons (x r : Lynx.Term) (c k : String) (hx : kind x c) :
    «kind_in?/2» (.atom k) (.cons x r) = if c = k then .ok Lynx.Term.true else «kind_in?/2» (.atom k) r := by
  unfold kind at hx
  conv => lhs; unfold «kind_in?/2»
  by_cases h : c = k <;> simp [hx, h, Erlang.erlang.«=:=/2»] <;> rfl

theorem unique_kinds_nil : «unique_kinds?/1» .nil = .ok Lynx.Term.true := rfl

theorem unique_kinds_cons (x r : Lynx.Term) (c : String) (hx : kind x c) :
    «unique_kinds?/1» (.cons x r) = (do
      let b ← «kind_in?/2» (.atom c) r
      match b with
      | .atom "true" => .ok Lynx.Term.false
      | .atom "false" => «unique_kinds?/1» r
      | _ => .error (.error (.atom "badarg"))) := by
  unfold kind at hx
  conv => lhs; unfold «unique_kinds?/1»
  simp [hx]
  rfl

theorem proof (card stage fix fp column head failed : Lynx.Term)
    (requires : «at_most_one_command_of_each_kind:requires/7» card stage fix fp column head failed =
      .ok Lynx.Term.true) :
    «at_most_one_command_of_each_kind:ensures/7» card stage fix fp column head failed = .ok Lynx.Term.true := by
  obtain ⟨hc, hs, ⟨a, rfl⟩, hfp, hb⟩ := event_facts requires
  obtain ⟨n, hn, _⟩ := binaries_length failed hb
  have hf := fix_cases card stage fp column head failed a n hc hs hfp hn (head_fact requires)
  have hr := fresh_cases card stage (.atom a) fp column head failed hc hs hb ⟨a, rfl⟩
  have hm := move_cases card stage (.atom a) fp column head failed hc hs
  have hE := ev_struct card stage (.atom a) fp column head failed
  rw [«at_most_one_command_of_each_kind:ensures/7», law_event, pick_ev _ hE]
  -- The tell comes with fewer than two failed commits, so with no Fresh Start; the notice of a stale Epic test comes, as
  -- the tell, with fewer than two failed commits; the Fresh Start of a failed review comes with no Fresh Start of red
  -- CI. So the three parts never give two Commands of one kind. `pick/1` starts no Engineer (conductor#203).
  rcases hf with hf | ⟨x, hf, hx, hlt⟩ | ⟨x, hf, hx, hlt⟩ | ⟨x, hf, hx | hx | hx, hrev⟩ | ⟨x, hf, hx, rfl⟩
  · generalize ev card stage (.atom a) fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
    simp [hf, hr, hm, Erlang.erlang.«++/2», Erlang.erlang.«length/1»,
      Elixir.Conductor.Laws.CommandPicker.«one_of_each_kind?/1», unique_kinds_nil, kind_in_nil] <;>
    (try simp only [unique_kinds_cons _ _ _ hy, kind_in_cons _ _ _ _ hy]) <;>
    (try simp only [unique_kinds_cons _ _ _ hz, kind_in_cons _ _ _ _ hz]) <;>
    simp [unique_kinds_nil, kind_in_nil]
  · have hr := fresh_short card stage (.atom a) fp column head failed n hs hb hn hlt
    generalize ev card stage (.atom a) fp column head failed = E at *
    rcases hm with hm | ⟨z, hm, hz⟩ <;>
    simp [hf, hr, hm, Erlang.erlang.«++/2», Erlang.erlang.«length/1»,
      Elixir.Conductor.Laws.CommandPicker.«one_of_each_kind?/1», unique_kinds_nil, kind_in_nil] <;>
    (try simp only [unique_kinds_cons _ _ _ hx, kind_in_cons _ _ _ _ hx]) <;>
    (try simp only [unique_kinds_cons _ _ _ hz, kind_in_cons _ _ _ _ hz]) <;>
    simp [unique_kinds_nil, kind_in_nil]
  -- The notice of a stale Epic test comes, as the tell, with fewer than two failed commits, so with no Fresh Start.
  · have hr := fresh_short card stage (.atom a) fp column head failed n hs hb hn hlt
    generalize ev card stage (.atom a) fp column head failed = E at *
    rcases hm with hm | ⟨z, hm, hz⟩ <;>
    simp [hf, hr, hm, Erlang.erlang.«++/2», Erlang.erlang.«length/1»,
      Elixir.Conductor.Laws.CommandPicker.«one_of_each_kind?/1», unique_kinds_nil, kind_in_nil] <;>
    (try simp only [unique_kinds_cons _ _ _ hx, kind_in_cons _ _ _ _ hx]) <;>
    (try simp only [unique_kinds_cons _ _ _ hz, kind_in_cons _ _ _ _ hz]) <;>
    simp [unique_kinds_nil, kind_in_nil]
  all_goals first
    | (generalize ev card stage (.atom a) fp column head failed = E at *
       rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
       simp [hf, hr, hm, Erlang.erlang.«++/2», Erlang.erlang.«length/1»,
         Elixir.Conductor.Laws.CommandPicker.«one_of_each_kind?/1», unique_kinds_nil, kind_in_nil] <;>
       (try simp only [unique_kinds_cons _ _ _ hx, kind_in_cons _ _ _ _ hx]) <;>
       (try simp only [unique_kinds_cons _ _ _ hy, kind_in_cons _ _ _ _ hy]) <;>
       (try simp only [unique_kinds_cons _ _ _ hz, kind_in_cons _ _ _ _ hz]) <;>
       simp [unique_kinds_nil, kind_in_nil])
    | (have hr := fresh_fix card stage fp column head failed hs hb
       generalize ev card stage (.atom "fresh_start") fp column head failed = E at *
       rcases hm with hm | ⟨z, hm, hz⟩ <;>
       simp [hf, hr, hm, Erlang.erlang.«++/2», Erlang.erlang.«length/1»,
         Elixir.Conductor.Laws.CommandPicker.«one_of_each_kind?/1», unique_kinds_nil, kind_in_nil] <;>
       (try simp only [unique_kinds_cons _ _ _ hx, kind_in_cons _ _ _ _ hx]) <;>
       (try simp only [unique_kinds_cons _ _ _ hz, kind_in_cons _ _ _ _ hz]) <;>
       simp [unique_kinds_nil, kind_in_nil])

/-- The text ":start_engineer" of the fingerprint of a start as one integer segment is a bitstring. -/
theorem start_text : ∃ bytes last valid,
    Lynx.Term.Bitstring.integerSegment (.integer 303494915524704649584815793353614706) (.integer 120) 1 false =
      .ok (.bitstring bytes last valid) := ⟨_, _, _, rfl⟩

/-- A list of starts of Engineers, as `starts/2` gives it: each Command is a `start_engineer`. -/
def Starts : Lynx.Term → Prop
  | .nil => True
  | .cons m t => kind m "start_engineer" ∧ Starts t
  | _ => False

/-- `starts/2` of a list of Cards by name and any count gives a list of starts. -/
theorem starts_shape (w : Lynx.Term) (hw : «binaries?/1» w = .ok Lynx.Term.true) :
    ∀ n : Int, ∃ s, «starts/2» w (.integer n) = .ok s ∧ Starts s := by
  induction w with
  | nil => intro n; exact ⟨.nil, by simp [«starts/2»], trivial⟩
  | cons c r _ ih =>
    intro n
    obtain ⟨hc, hr⟩ := binaries_cons hw
    obtain ⟨bytes, rfl⟩ := binary_cases hc
    obtain ⟨tb, tl, tv, ht⟩ := start_text
    obtain ⟨s, hs, hS⟩ := ih hr (n - 1)
    by_cases hn : 0 < n
    · unfold «starts/2»
      simp [hn, ht, hs, aligned, Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
        Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
      simp [Starts, kind, Lynx.Term.getMapKeys, hS]
    · unfold «starts/2»
      simp [hn]
      simp [Starts]
  | _ => simp [«binaries?/1»] at hw

/-- The starts give no update: `updates_of/1` of the starts followed by `u` is `updates_of/1` of `u`. -/
theorem starts_skip (s : Lynx.Term) (hS : Starts s) (u : Lynx.Term) :
    ∃ x, Erlang.erlang.«++/2» s u = .ok x ∧ «updates_of/1» x = «updates_of/1» u := by
  induction s with
  | nil => exact ⟨u, by simp [Erlang.erlang.«++/2»], rfl⟩
  | cons m t _ ih =>
    obtain ⟨hm, ht⟩ := hS
    obtain ⟨x, hx, hux⟩ := ih ht
    refine ⟨.cons m x, by simp [Erlang.erlang.«++/2», hx], ?_⟩
    unfold kind at hm
    rw [← hux]
    conv => lhs; unfold «updates_of/1»
    simp [hm]
  | _ => simp [Starts] at hS

/-- The update of the head `c` at `h` for the master commit `m`, as `updates/1` gives it (conductor#574). -/
def cmd (c h m : Lynx.Term) : Lynx.Term :=
  .map [(.atom "fix", .atom "true"), (.atom "master", m), (.atom "head", h), (.atom "fingerprint", h),
    (.atom "card", c), (.atom "command", .atom "update_branch")]

/-- `master/1` gives a value for any entry of a merge order. -/
theorem master_ok (y : Lynx.Term) : ∃ m, «master/1» y = .ok m := by
  unfold «master/1»
  dsimp only
  split
  · exact ⟨_, rfl⟩
  · exact ⟨_, rfl⟩

/-- `updates/1` of a list of repos gives the updates that `turns?/2` expects of it: one for the head of each repo
whose turn no Card holds, in the order of the repos, and nothing else. -/
theorem updates_turns (m : Lynx.Term) (hm : «list?/1» m = .ok Lynx.Term.true) :
    ∃ U, «updates/1» m = .ok U ∧ «updates_of/1» U = .ok U ∧ «turns?/2» U m = .ok Lynx.Term.true := by
  induction m with
  | nil =>
    refine ⟨.nil, ?_, ?_, ?_⟩
    · unfold «updates/1»; simp
    · unfold «updates_of/1»; simp
    · unfold «turns?/2»; simp
  | cons x r _ ih =>
    have hm' : «list?/1» r = .ok Lynx.Term.true := by
      unfold «list?/1» at hm; simpa using hm
    obtain ⟨U, hU, hof, ht⟩ := ih hm'
    by_cases hp : ∃ y b c h, Lynx.Term.getMapKeys [.atom "held", .atom "order"] x = [.atom "false", .cons y b] ∧
        Lynx.Term.getMapKeys [.atom "card", .atom "head"] y = [c, h]
    · obtain ⟨y, b, c, h, hk, hy⟩ := hp
      obtain ⟨m, hmm⟩ := master_ok y
      refine ⟨.cons (cmd c h m) U, ?_, ?_, ?_⟩
      · unfold «updates/1»; simp [hk, hy, hU, hmm, cmd]
      · unfold «updates_of/1»; simp [cmd, Lynx.Term.getMapKeys, hof]
      · unfold «turns?/2»; simp [hk, hy]
        unfold «head_first?/4»
        simp [cmd, Lynx.Term.getMapKeys, ht, Erlang.erlang.«and/2»]
    · refine ⟨U, ?_, hof, ?_⟩
      · unfold «updates/1»; simp
        split
        · split
          · rename_i hk _ _ _ hy; exact absurd ⟨_, _, _, _, hk, hy⟩ hp
          · simp [hU]
        · simp [hU]
      · unfold «turns?/2»; simp
        split
        · split
          · rename_i hk _ _ _ hy; exact absurd ⟨_, _, _, _, hk, hy⟩ hp
          · simp [ht]
        · simp [ht]
  | _ => simp [«list?/1»] at hm

/-- An integer, as `is_integer/1` accepts it. -/
theorem integer_cases {t : Lynx.Term} (h : Erlang.erlang.«is_integer/1» t = .ok Lynx.Term.true) :
    ∃ n : Int, t = .integer n := by
  cases t <;> simp [Erlang.erlang.«is_integer/1»] at h ⊢

/-- The law for the Build queue (conductor#548): `admit/1` gives the starts of the Engineers, which hold no update,
then the updates of `updates/1`. So its updates are one for the head of each repo whose turn no Card holds. -/
theorem queue_proof (waiting running limit merging : Lynx.Term)
    (requires : «at_most_one_command_of_each_kind_per_repo:requires/4» waiting running limit merging =
      .ok Lynx.Term.true) :
    «at_most_one_command_of_each_kind_per_repo:ensures/4» waiting running limit merging = .ok Lynx.Term.true := by
  unfold «at_most_one_command_of_each_kind_per_repo:requires/4» at requires
  obtain ⟨h3, hm⟩ := andAlso_true requires
  obtain ⟨h2, hl⟩ := andAlso_true h3
  obtain ⟨hw, hr⟩ := andAlso_true h2
  obtain ⟨r, rfl⟩ := integer_cases hr
  obtain ⟨l, rfl⟩ := integer_cases hl
  obtain ⟨s, hs, hS⟩ := starts_shape waiting hw (l - r)
  obtain ⟨U, hU, hof, ht⟩ := updates_turns merging hm
  obtain ⟨x, hx, hux⟩ := starts_skip s hS U
  unfold «at_most_one_command_of_each_kind_per_repo:ensures/4» «admit/1»
  simp [Lynx.Term.getMapKeys, hs, hU, hx, hux, hof, ht]

end AtMostOneCommandOfEachKind

namespace MoveCarriesItsColumn
open Common Picker

theorem proof (card stage column : Lynx.Term)
    (requires : «move_carries_its_column:requires/3» card stage column = .ok Lynx.Term.true) :
    «move_carries_its_column:ensures/3» card stage column = .ok Lynx.Term.true := by
  have hs := (andAlso_true (andAlso_true requires).1).2
  have hc := (andAlso_true (andAlso_true requires).1).1
  obtain ⟨bytes, rfl⟩ := binary_cases hc
  obtain ⟨cbytes, clast, cvalid, hcolon⟩ := colon_text
  rcases later_bool stage column with hl | hl <;>
  rcases stage_cases stage hs with rfl | rfl | rfl | rfl <;>
  simp [«move_carries_its_column:ensures/3», «pick/1», «fix/1», hcolon,
    «fresh_start/1», «move/1», hl, Erlang.erlang.«atom_to_binary/1», Erlang.erlang.«atom_to_binary/2»,
    Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
    Lynx.Term.Bitstring.bitSize, Erlang.erlang.«++/2», aligned, Lynx.Term.Bitstring.ofBits, Except.bind,
    «moves_carry?/2», Elixir.Conductor.Laws.CommandPicker.«column_of/1»,
    Elixir.Conductor.Core.CommandPicker.«column_of/1», Lynx.Term.getMapKeys]

end MoveCarriesItsColumn

namespace LaterFollowsTheStageOrder
open Common Picker

/-- For each pair of the four Stages, `later?/2` of the column of the second gives what the places of the law give. -/
theorem proof (stage other : Lynx.Term)
    (requires : «later_follows_the_stage_order:requires/2» stage other = .ok Lynx.Term.true) :
    «later_follows_the_stage_order:ensures/2» stage other = .ok Lynx.Term.true := by
  have hs := (andAlso_true requires).1
  have ho := (andAlso_true requires).2
  rcases stage_cases stage hs with rfl | rfl | rfl | rfl <;>
  rcases stage_cases other ho with rfl | rfl | rfl | rfl <;>
  simp [«later_follows_the_stage_order:ensures/2», «later?/2», «stage_rank/1», «column_rank/1», «place/1»,
    Elixir.Conductor.Laws.CommandPicker.«column_of/1», Erlang.erlang.«is_integer/1», Except.bind] <;> decide

end LaterFollowsTheStageOrder

namespace RunAgainRunsTheFix
open Common Picker AtMostOneCommandOfEachKind

/-- The pairs of a Stage and a fix of `stops?/2`: each fix at the Stage where its Check stops a Card. -/
theorem stops_cases {stage : Lynx.Term} {a : String} (h : «stops?/2» stage (.atom a) = .ok Lynx.Term.true) :
    (stage = .atom "build" ∧ (a = "fresh_start" ∨ a = "notify_engineer" ∨ a = "review_code" ∨
      a = "tell_engineer" ∨ a = "update_branch")) ∨
    (stage = .atom "review" ∧ (a = "find_shortcuts" ∨ a = "merge_pull_request" ∨ a = "review_code")) := by
  unfold «stops?/2» at h
  split at h <;> simp_all

set_option maxHeartbeats 800000 in
/-- `fix/1` gives the fix `a` of an Event at a Stage where its Check stops a Card, with a fingerprint: the code review
in Build (conductor#473) and in Review, the Fresh Start of a failed review, the search for shortcut tags and the merge;
and the tell of red CI and the notice of a stale Epic test while CI failed on fewer than two commits. -/
theorem fix_gives (card stage fp column head failed : Lynx.Term) (a : String) (n : Int)
    (hc : Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true)
    (hfp : Erlang.erlang.«is_binary/1» fp = .ok Lynx.Term.true)
    (hh : Erlang.erlang.«is_binary/1» head = .ok Lynx.Term.true)
    (hn : Erlang.erlang.«length/1» failed = .ok (.integer n))
    (h : (stage = .atom "build" ∧ (a = "review_code" ∨ a = "fresh_start" ∨
            ((a = "tell_engineer" ∨ a = "notify_engineer") ∧ n < 2))) ∨
         (stage = .atom "review" ∧ (a = "review_code" ∨ a = "find_shortcuts" ∨ a = "merge_pull_request"))) :
    ∃ x, «fix/1» (ev card stage (.atom a) fp column head failed) = .ok (.list [x]) ∧ kind x a := by
  obtain ⟨cbytes, rfl⟩ := binary_cases hc
  obtain ⟨bytes, rfl⟩ := binary_cases hfp
  obtain ⟨hbytes, rfl⟩ := binary_cases hh
  rcases h with ⟨rfl, rfl | rfl | ⟨rfl | rfl, hlt⟩⟩ | ⟨rfl, rfl | rfl | rfl⟩
  all_goals first
    | (simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind, aligned, hn, hlt,
        Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
        Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]; done)
    | (simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, kind, aligned, hn,
        Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
        Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]; done)

set_option maxHeartbeats 800000 in
/-- `fix/1` gives no Command for the update of a branch, which `update/1` picks, and none for the tell of red CI or
the notice of a stale Epic test while CI failed on two or more commits. -/
theorem fix_none (card fp column head failed : Lynx.Term) (a : String) (n : Int)
    (hfp : Erlang.erlang.«is_binary/1» fp = .ok Lynx.Term.true)
    (hh : Erlang.erlang.«is_binary/1» head = .ok Lynx.Term.true)
    (hn : Erlang.erlang.«length/1» failed = .ok (.integer n))
    (h : a = "update_branch" ∨ ((a = "tell_engineer" ∨ a = "notify_engineer") ∧ ¬ n < 2)) :
    «fix/1» (ev card (.atom "build") (.atom a) fp column head failed) = .ok .nil := by
  obtain ⟨bytes, rfl⟩ := binary_cases hfp
  obtain ⟨hbytes, rfl⟩ := binary_cases hh
  rcases h with rfl | ⟨rfl | rfl, hlt⟩
  · simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, hn]
  all_goals simp [«fix/1», «review/3», Erlang.erlang.«is_binary/1», ev, Lynx.Term.getMapKeys, hn, hlt]

/-- `fresh_start/1` gives one Fresh Start in Build while CI failed on two or more commits, unless the fix is the Fresh
Start of a failed review. -/
theorem fresh_long (card fp column head failed : Lynx.Term) (a : String) (n : Int)
    (hc : Erlang.erlang.«is_binary/1» card = .ok Lynx.Term.true)
    (hb : «binaries?/1» failed = .ok Lynx.Term.true)
    (hn : Erlang.erlang.«length/1» failed = .ok (.integer n)) (h2 : ¬ n < 2) (ha : ¬ a = "fresh_start") :
    ∃ y, «fresh_start/1» (ev card (.atom "build") (.atom a) fp column head failed) = .ok (.list [y]) ∧
      kind y "fresh_start" := by
  obtain ⟨bytes, rfl⟩ := binary_cases hc
  cases failed with
  | cons f0 r =>
    cases r with
    | cons f1 w =>
      have hw := (binaries_cons (binaries_cons hb).2).2
      obtain ⟨lb, hlb, hlbin⟩ := (last_binary w hw).2 f1 (.atom "nil") (binaries_cons (binaries_cons hb).2).1
      obtain ⟨lbytes, rfl⟩ := binary_cases hlbin
      have hlast : Elixir.List.«last/1» (.cons f0 (.cons f1 w)) =
          .ok (.bitstring lbytes 0 (Lynx.Term.Bitstring.valid_aligned lbytes)) := hlb
      obtain ⟨tbytes, tlast, tvalid, htext⟩ := fresh_start_text
      simp [«fresh_start/1», ev, Lynx.Term.getMapKeys, hlast, kind, aligned, htext, neq_atom, ha,
        Lynx.Term.Bitstring.binarySegment, Lynx.Term.Bitstring.append,
        Lynx.Term.Bitstring.bitSize, Lynx.Term.Bitstring.ofBits, Except.bind]
    | _ => exfalso; simp [Erlang.erlang.«length/1»] at hn <;> omega
  | _ => exfalso; simp [Erlang.erlang.«length/1»] at hn <;> omega

/-- `kind_in?/2` of a list of one Command, as `++/2` leaves the last Command of a list. -/
theorem kind_in_one (x : Lynx.Term) (c k : String) (hx : kind x c) :
    «kind_in?/2» (.atom k) (.list [x]) = if c = k then .ok Lynx.Term.true else .ok Lynx.Term.false := by
  unfold kind at hx
  conv => lhs; unfold «kind_in?/2»
  by_cases h : c = k <;> simp [hx, h, Erlang.erlang.«=:=/2»] <;> rfl

/-- `update/1` gives the update of a branch for its fix, with a fingerprint and a commit, and no Command for any
other fix. -/
theorem update_gives (card stage fp column head failed : Lynx.Term)
    (hfp : Erlang.erlang.«is_binary/1» fp = .ok Lynx.Term.true)
    (hh : Erlang.erlang.«is_binary/1» head = .ok Lynx.Term.true) :
    ∃ w, «update/1» (ev card stage (.atom "update_branch") fp column head failed) = .ok (.list [w]) ∧
      kind w "update_branch" := by
  obtain ⟨bytes, rfl⟩ := binary_cases hfp
  obtain ⟨hbytes, rfl⟩ := binary_cases hh
  simp [«update/1», ev, Lynx.Term.getMapKeys, kind, Erlang.erlang.«is_binary/1»]

theorem update_other (card stage fp column head failed : Lynx.Term) (a : String) (ha : ¬ a = "update_branch") :
    «update/1» (ev card stage (.atom a) fp column head failed) = .ok .nil := by
  simp [«update/1», ev, Lynx.Term.getMapKeys, ha]

theorem proof (card stage fix fp column head failed : Lynx.Term)
    (requires : «run_again_runs_the_fix:requires/7» card stage fix fp column head failed = .ok Lynx.Term.true) :
    «run_again_runs_the_fix:ensures/7» card stage fix fp column head failed = .ok Lynx.Term.true := by
  obtain ⟨h4, hst⟩ := andAlso_true requires
  obtain ⟨h3, hh⟩ := andAlso_true h4
  obtain ⟨h2, hfp⟩ := andAlso_true h3
  obtain ⟨hc, hs, ⟨a, rfl⟩, _, hb⟩ := event_facts h2
  obtain ⟨n, hn, _⟩ := binaries_length failed hb
  have hE := ev_struct card stage (.atom a) fp column head failed
  rw [«run_again_runs_the_fix:ensures/7», law_event]
  simp only [«fix_commands/1», pick_ev _ hE]
  have hm := move_cases card stage (.atom a) fp column head failed hc hs
  rcases stops_cases hst with ⟨rfl, rfl | rfl | rfl | rfl | rfl⟩ | ⟨rfl, rfl | rfl | rfl⟩
  · -- fresh_start in Build: `fix/1` gives it first.
    obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "build") fp column head failed "fresh_start" n hc hfp hh hn (by simp)
    have hu := update_other card (.atom "build") fp column head failed "fresh_start" (by simp)
    have hr := fresh_cases card (.atom "build") (.atom "fresh_start") fp column head failed hc hs hb ⟨_, rfl⟩
    generalize ev card (.atom "build") (.atom "fresh_start") fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
      simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
      (try simp only [kind_in_cons _ _ _ _ hx]) <;>
      (try simp only [kind_in_cons _ _ _ _ hy]) <;>
      (try simp only [kind_in_cons _ _ _ _ hz]) <;>
      (try simp only [kind_in_one _ _ _ hx]) <;>
      simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- notify_engineer in Build: `fix/1` gives it while CI failed on fewer than two commits, and else the Fresh Start replaces
    -- it.
    by_cases hlt : n < 2
    · obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "build") fp column head failed "notify_engineer" n hc hfp hh hn (by simp [hlt])
      have hu := update_other card (.atom "build") fp column head failed "notify_engineer" (by simp)
      have hr := fresh_short card (.atom "build") (.atom "notify_engineer") fp column head failed n hs hb hn hlt
      generalize ev card (.atom "build") (.atom "notify_engineer") fp column head failed = E at *
      rcases hm with hm | ⟨z, hm, hz⟩ <;>
        simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
        (try simp only [kind_in_cons _ _ _ _ hx]) <;>
        (try simp only [kind_in_cons _ _ _ _ hy]) <;>
        (try simp only [kind_in_cons _ _ _ _ hz]) <;>
        (try simp only [kind_in_one _ _ _ hx]) <;>
        simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
    · have hf := fix_none card fp column head failed "notify_engineer" n hfp hh hn (by simp [hlt])
      obtain ⟨y, hr, hy⟩ := fresh_long card fp column head failed "notify_engineer" n hc hb hn hlt (by simp)
      have hu := update_other card (.atom "build") fp column head failed "notify_engineer" (by simp)
      generalize ev card (.atom "build") (.atom "notify_engineer") fp column head failed = E at *
      rcases hm with hm | ⟨z, hm, hz⟩ <;>
        simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
        (try simp only [kind_in_cons _ _ _ _ hy]) <;>
        (try simp only [kind_in_cons _ _ _ _ hz]) <;>
        (try simp only [kind_in_one _ _ _ hx]) <;>
        simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- review_code in Build: `fix/1` gives it first.
    obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "build") fp column head failed "review_code" n hc hfp hh hn (by simp)
    have hu := update_other card (.atom "build") fp column head failed "review_code" (by simp)
    have hr := fresh_cases card (.atom "build") (.atom "review_code") fp column head failed hc hs hb ⟨_, rfl⟩
    generalize ev card (.atom "build") (.atom "review_code") fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
      simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
      (try simp only [kind_in_cons _ _ _ _ hx]) <;>
      (try simp only [kind_in_cons _ _ _ _ hy]) <;>
      (try simp only [kind_in_cons _ _ _ _ hz]) <;>
      (try simp only [kind_in_one _ _ _ hx]) <;>
      simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- tell_engineer in Build: `fix/1` gives it while CI failed on fewer than two commits, and else the Fresh Start replaces
    -- it.
    by_cases hlt : n < 2
    · obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "build") fp column head failed "tell_engineer" n hc hfp hh hn (by simp [hlt])
      have hu := update_other card (.atom "build") fp column head failed "tell_engineer" (by simp)
      have hr := fresh_short card (.atom "build") (.atom "tell_engineer") fp column head failed n hs hb hn hlt
      generalize ev card (.atom "build") (.atom "tell_engineer") fp column head failed = E at *
      rcases hm with hm | ⟨z, hm, hz⟩ <;>
        simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
        (try simp only [kind_in_cons _ _ _ _ hx]) <;>
        (try simp only [kind_in_cons _ _ _ _ hy]) <;>
        (try simp only [kind_in_cons _ _ _ _ hz]) <;>
        (try simp only [kind_in_one _ _ _ hx]) <;>
        simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
    · have hf := fix_none card fp column head failed "tell_engineer" n hfp hh hn (by simp [hlt])
      obtain ⟨y, hr, hy⟩ := fresh_long card fp column head failed "tell_engineer" n hc hb hn hlt (by simp)
      have hu := update_other card (.atom "build") fp column head failed "tell_engineer" (by simp)
      generalize ev card (.atom "build") (.atom "tell_engineer") fp column head failed = E at *
      rcases hm with hm | ⟨z, hm, hz⟩ <;>
        simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
        (try simp only [kind_in_cons _ _ _ _ hy]) <;>
        (try simp only [kind_in_cons _ _ _ _ hz]) <;>
        (try simp only [kind_in_one _ _ _ hx]) <;>
        simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- update_branch in Build: `update/1` gives it, after the Fresh Start and the move.
    have hf := fix_none card fp column head failed "update_branch" n hfp hh hn (by simp)
    obtain ⟨x, hu, hx⟩ := update_gives card (.atom "build") fp column head failed hfp hh
    have hr := fresh_cases card (.atom "build") (.atom "update_branch") fp column head failed hc hs hb ⟨_, rfl⟩
    generalize ev card (.atom "build") (.atom "update_branch") fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
      simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
      (try simp only [kind_in_cons _ _ _ _ hx]) <;>
      (try simp only [kind_in_cons _ _ _ _ hy]) <;>
      (try simp only [kind_in_cons _ _ _ _ hz]) <;>
      (try simp only [kind_in_one _ _ _ hx]) <;>
      simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- find_shortcuts in Review: `fix/1` gives it first.
    obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "review") fp column head failed "find_shortcuts" n hc hfp hh hn (by simp)
    have hu := update_other card (.atom "review") fp column head failed "find_shortcuts" (by simp)
    have hr := fresh_cases card (.atom "review") (.atom "find_shortcuts") fp column head failed hc hs hb ⟨_, rfl⟩
    generalize ev card (.atom "review") (.atom "find_shortcuts") fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
      simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
      (try simp only [kind_in_cons _ _ _ _ hx]) <;>
      (try simp only [kind_in_cons _ _ _ _ hy]) <;>
      (try simp only [kind_in_cons _ _ _ _ hz]) <;>
      (try simp only [kind_in_one _ _ _ hx]) <;>
      simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- merge_pull_request in Review: `fix/1` gives it first.
    obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "review") fp column head failed "merge_pull_request" n hc hfp hh hn (by simp)
    have hu := update_other card (.atom "review") fp column head failed "merge_pull_request" (by simp)
    have hr := fresh_cases card (.atom "review") (.atom "merge_pull_request") fp column head failed hc hs hb ⟨_, rfl⟩
    generalize ev card (.atom "review") (.atom "merge_pull_request") fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
      simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
      (try simp only [kind_in_cons _ _ _ _ hx]) <;>
      (try simp only [kind_in_cons _ _ _ _ hy]) <;>
      (try simp only [kind_in_cons _ _ _ _ hz]) <;>
      (try simp only [kind_in_one _ _ _ hx]) <;>
      simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]
  · -- review_code in Review: `fix/1` gives it first.
    obtain ⟨x, hf, hx⟩ := fix_gives card (.atom "review") fp column head failed "review_code" n hc hfp hh hn (by simp)
    have hu := update_other card (.atom "review") fp column head failed "review_code" (by simp)
    have hr := fresh_cases card (.atom "review") (.atom "review_code") fp column head failed hc hs hb ⟨_, rfl⟩
    generalize ev card (.atom "review") (.atom "review_code") fp column head failed = E at *
    rcases hr with hr | ⟨y, hr, hy⟩ <;> rcases hm with hm | ⟨z, hm, hz⟩ <;>
      simp [hf, hr, hm, hu, Erlang.erlang.«++/2», «runs?/2»] <;>
      (try simp only [kind_in_cons _ _ _ _ hx]) <;>
      (try simp only [kind_in_cons _ _ _ _ hy]) <;>
      (try simp only [kind_in_cons _ _ _ _ hz]) <;>
      (try simp only [kind_in_one _ _ _ hx]) <;>
      simp [kind_in_nil, «replaced?/1», Lynx.Except.orElse, Lynx.Except.andAlso]

end RunAgainRunsTheFix
