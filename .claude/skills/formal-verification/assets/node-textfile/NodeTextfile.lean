import Std

namespace NodeTextfile

structure Evaluation where
  reachable : Bool
  readError : Bool

def eligible (evaluation : Evaluation) : Bool :=
  evaluation.reachable && evaluation.readError

def streak : List Evaluation → Nat
  | [] => 0
  | evaluation :: earlier =>
    if eligible evaluation then streak earlier + 1 else 0

def held : Nat → List Evaluation → Prop
  | 0, _ => True
  | _ + 1, [] => False
  | count + 1, evaluation :: earlier =>
    eligible evaluation = true ∧ held count earlier

theorem streak_exact (count : Nat) (history : List Evaluation) :
    count ≤ streak history ↔ held count history := by
  induction count generalizing history with
  | zero => simp [held]
  | succ count ih =>
    cases history with
    | nil => simp [streak, held]
    | cons evaluation earlier =>
      cases h : eligible evaluation <;> simp [streak, held, h, ih]

theorem unreachable_resets (evaluation : Evaluation) (earlier : List Evaluation)
    (unreachable : evaluation.reachable = false) :
    streak (evaluation :: earlier) = 0 := by
  simp [streak, eligible, unreachable]

def firing (minutes : Nat) (history : List Evaluation) : Bool :=
  decide (minutes + 1 ≤ streak history)

theorem fires_exactly_after_hold (minutes : Nat) (history : List Evaluation) :
    firing minutes history = true ↔ held (minutes + 1) history := by
  simpa [firing] using streak_exact (minutes + 1) history

end NodeTextfile
