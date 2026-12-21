module

public import GraphinaVerification.Bfs

@[expose] public section

namespace GraphinaVerification

open Graph

/--
Helper loop for `connectedComponents` over a list of candidate node indices.
Each newly discovered live node `u` triggers `bfs g u` to collect its component.
-/
def connectedComponentsAux (g : Graph) :
    List Nat → (Nat → Bool) → List (List Nat) → List (List Nat)
  | [], _, acc => acc
  | u :: rest, seen, acc =>
      if g.live u && !seen u then
        let comp := bfs g u
        let seen' := fun x => seen x || comp.elem x
        connectedComponentsAux g rest seen' (acc ++ [comp])
      else
        connectedComponentsAux g rest seen acc

/-- Executable connected components on `Graph` via repeated `bfs`. -/
def connectedComponents (g : Graph) : List (List Nat) :=
  connectedComponentsAux g (List.range g.nodeBound) (fun _ => false) []

private structure CcInv (g : Graph) (covered : Nat → Prop)
    (seen : Nat → Bool) (acc : List (List Nat)) : Prop where
  nonempty : ∀ c ∈ acc, c ≠ []
  nodup : ∀ c ∈ acc, c.Nodup
  disjoint : acc.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂)
  reach_rep : ∀ c ∈ acc, ∃ r, g.live r = true ∧ ∀ v, v ∈ c ↔ g.Reachable r v
  seen_iff : ∀ x, seen x = true ↔ ∃ c ∈ acc, x ∈ c
  covered_seen : ∀ u, covered u → g.live u = true → seen u = true

private theorem connectedComponentsAux_spec {g : Graph}
    (hwf : g.WellFormed) (hsym : g.Symmetric) :
    ∀ (nodes : List Nat) (covered : Nat → Prop) (seen : Nat → Bool) (acc : List (List Nat)),
      CcInv g covered seen acc →
      let res := connectedComponentsAux g nodes seen acc
      (∀ c ∈ res, c ≠ []) ∧
      (∀ c ∈ res, c.Nodup) ∧
      res.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) ∧
      (∀ c ∈ res, ∃ r, g.live r = true ∧ ∀ v, v ∈ c ↔ g.Reachable r v) ∧
      (∀ u, (covered u ∨ u ∈ nodes) → g.live u = true → ∃ c ∈ res, u ∈ c) := by
  intro nodes
  induction nodes with
  | nil =>
      intro covered seen acc hinv
      simp only [connectedComponentsAux]
      refine ⟨hinv.nonempty, hinv.nodup, hinv.disjoint, hinv.reach_rep, ?_⟩
      intro u hu hlive
      rcases hu with hcov | hmem
      · exact (hinv.seen_iff u).mp (hinv.covered_seen u hcov hlive)
      · simp at hmem
  | cons u rest ih =>
      intro covered seen acc hinv
      simp only [connectedComponentsAux]
      by_cases hcond : (g.live u && !seen u) = true
      · simp only [hcond, ↓reduceIte]
        have hu_live : g.live u = true := by
          cases h1 : g.live u <;> cases h2 : seen u <;> simp_all
        have hu_not_seen : seen u = false := by
          cases h1 : g.live u <;> cases h2 : seen u <;> simp_all
        let comp := bfs g u
        let seen' : Nat → Bool := fun x => seen x || comp.elem x
        let covered' : Nat → Prop := fun x => covered x ∨ x = u
        have hcomp_ne : comp ≠ [] := by
          intro hnil
          have hh := bfs_head hwf hu_live
          change comp.head? = some u at hh
          rw [hnil] at hh
          simp at hh
        have hcomp_nodup : comp.Nodup := bfs_nodup hwf
        have hcomp_reach : ∀ v, v ∈ comp ↔ g.Reachable u v :=
          bfs_mem_iff_reachable hwf hu_live
        have hcomp_disj : ∀ c ∈ acc, ∀ x, x ∈ c → x ∉ comp := by
          intro c hc x hxc hxcomp
          rcases hinv.reach_rep c hc with ⟨r, _, hr_iff⟩
          have hrx : g.Reachable r x := (hr_iff x).mp hxc
          have hux : g.Reachable u x := (hcomp_reach x).mp hxcomp
          have hxu : g.Reachable x u := hux.symm hsym
          have hru : g.Reachable r u := hrx.trans hxu
          have huc : u ∈ c := (hr_iff u).mpr hru
          have hseen_u : seen u = true := (hinv.seen_iff u).mpr ⟨c, hc, huc⟩
          rw [hu_not_seen] at hseen_u
          contradiction
        have hinv' : CcInv g covered' seen' (acc ++ [comp]) := by
          refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
          · intro c hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hinv.nonempty c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact hcomp_ne
          · intro c hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hinv.nodup c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact hcomp_nodup
          · refine List.pairwise_append.mpr ⟨hinv.disjoint, List.pairwise_singleton _ _, ?_⟩
            intro c hc c' hc'
            simp only [List.mem_singleton] at hc'
            subst hc'
            exact hcomp_disj c hc
          · intro c hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hinv.reach_rep c h1
            · simp only [List.mem_singleton] at h2; subst h2
              exact ⟨u, hu_live, hcomp_reach⟩
          · intro x
            simp only [seen', Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq]
            constructor
            · rintro (hx_s | hx_c)
              · rcases (hinv.seen_iff x).mp hx_s with ⟨c, hc, hxc⟩
                exact ⟨c, List.mem_append.mpr (Or.inl hc), hxc⟩
              · exact ⟨comp, List.mem_append.mpr (Or.inr List.mem_cons_self), hx_c⟩
            · rintro ⟨c, hc, hxc⟩
              rcases List.mem_append.mp hc with h1 | h2
              · left; exact (hinv.seen_iff x).mpr ⟨c, h1, hxc⟩
              · simp only [List.mem_singleton] at h2; subst h2; exact Or.inr hxc
          · intro w hw hwl
            simp only [seen', Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq]
            rcases hw with hcov | rfl
            · exact Or.inl (hinv.covered_seen w hcov hwl)
            · right; exact (hcomp_reach w).mpr (Reachable.refl hwl)
        have hrec := ih covered' seen' (acc ++ [comp]) hinv'
        rcases hrec with ⟨hne, hnd, hpw, hrr, hcov_res⟩
        refine ⟨hne, hnd, hpw, hrr, ?_⟩
        intro w hw hwl
        apply hcov_res w _ hwl
        rcases hw with hcov | hmem
        · exact Or.inl (Or.inl hcov)
        · rcases List.mem_cons.mp hmem with rfl | hrest
          · exact Or.inl (Or.inr rfl)
          · exact Or.inr hrest
      · have hcond_f : (g.live u && !seen u) = false := by
          cases h : (g.live u && !seen u) <;> simp_all
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        let covered' : Nat → Prop := fun x => covered x ∨ x = u
        have hinv' : CcInv g covered' seen acc := by
          refine ⟨hinv.nonempty, hinv.nodup, hinv.disjoint, hinv.reach_rep, hinv.seen_iff, ?_⟩
          intro w hw hwl
          rcases hw with hcov | rfl
          · exact hinv.covered_seen w hcov hwl
          · cases hsu : seen w
            · exfalso
              simp only [hwl, hsu, Bool.not_false, Bool.and_self] at hcond_f
              contradiction
            · rfl
        have hrec := ih covered' seen acc hinv'
        rcases hrec with ⟨hne, hnd, hpw, hrr, hcov_res⟩
        refine ⟨hne, hnd, hpw, hrr, ?_⟩
        intro w hw hwl
        apply hcov_res w _ hwl
        rcases hw with hcov | hmem
        · exact Or.inl (Or.inl hcov)
        · rcases List.mem_cons.mp hmem with rfl | hrest
          · exact Or.inl (Or.inr rfl)
          · exact Or.inr hrest

private theorem ccInv_init (g : Graph) :
    CcInv g (fun _ => False) (fun _ => false) [] where
  nonempty := by intro c hc; simp at hc
  nodup := by intro c hc; simp at hc
  disjoint := List.Pairwise.nil
  reach_rep := by intro c hc; simp at hc
  seen_iff := by intro x; simp
  covered_seen := by intro _ h; exact False.elim h

/-! ### Main Connected Components Theorems -/

/-- Every component returned by `connectedComponents` is non-empty. -/
theorem connectedComponents_nonempty {g : Graph} (hwf : g.WellFormed) (hsym : g.Symmetric) :
    ∀ c ∈ connectedComponents g, c ≠ [] :=
  (connectedComponentsAux_spec hwf hsym (List.range g.nodeBound) _ _ [] (ccInv_init g)).1

/-- Every component returned by `connectedComponents` has no duplicate nodes. -/
theorem connectedComponents_nodup {g : Graph} (hwf : g.WellFormed) (hsym : g.Symmetric) :
    ∀ c ∈ connectedComponents g, c.Nodup :=
  (connectedComponentsAux_spec hwf hsym (List.range g.nodeBound) _ _ [] (ccInv_init g)).2.1

/-- Distinct components returned by `connectedComponents` are pairwise disjoint. -/
theorem connectedComponents_disjoint {g : Graph} (hwf : g.WellFormed) (hsym : g.Symmetric) :
    (connectedComponents g).Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) :=
  (connectedComponentsAux_spec hwf hsym (List.range g.nodeBound) _ _ [] (ccInv_init g)).2.2.1

/--
`connectedComponents g` covers every live node and contains only live nodes.
-/
theorem connectedComponents_cover {g : Graph} (hwf : g.WellFormed) (hsym : g.Symmetric) :
    ∀ u, g.live u = true ↔ ∃ c ∈ connectedComponents g, u ∈ c := by
  have hspec := connectedComponentsAux_spec hwf hsym (List.range g.nodeBound) _ _ [] (ccInv_init g)
  rcases hspec with ⟨_, _, _, hrr, hcov⟩
  intro u
  constructor
  · intro hu
    exact hcov u (Or.inr (List.mem_range.mpr (hwf.1 u hu))) hu
  · rintro ⟨c, hc, huc⟩
    rcases hrr c hc with ⟨r, _, hr_iff⟩
    exact ((hr_iff u).mp huc).live_right

/--
Two nodes belong to the same component of `connectedComponents g` if and only if
they are reachable from each other.
-/
theorem connectedComponents_same_iff_reachable {g : Graph}
    (hwf : g.WellFormed) (hsym : g.Symmetric) :
    ∀ c ∈ connectedComponents g, ∀ u ∈ c, ∀ v, v ∈ c ↔ g.Reachable u v := by
  have hspec := connectedComponentsAux_spec hwf hsym (List.range g.nodeBound) _ _ [] (ccInv_init g)
  have hrr := hspec.2.2.2.1
  intro c hc u huc v
  rcases hrr c hc with ⟨r, _, hr_iff⟩
  have hru : g.Reachable r u := (hr_iff u).mp huc
  have hur : g.Reachable u r := hru.symm hsym
  constructor
  · intro hvc
    exact hur.trans ((hr_iff v).mp hvc)
  · intro huv
    exact (hr_iff v).mpr (hru.trans huv)

end GraphinaVerification

end
