module

public import GraphinaVerification.Graph

@[expose] public section

namespace GraphinaVerification

open Graph

/--
Fuel-bounded iterative preorder DFS loop over an explicit stack of `(node, remaining_neighbors)`
frames, matching Graphina's `dfs` visitation order.
-/
def dfsLoop (g : Graph) :
    Nat → (Nat → Bool) → List (Nat × List Nat) → List Nat → List Nat
  | 0, _, _, order => order
  | _ + 1, _, [], order => order
  | fuel + 1, visited, (_, []) :: rest, order =>
      dfsLoop g fuel visited rest order
  | fuel + 1, visited, (u, v :: nbrs) :: rest, order =>
      if g.live v && !visited v then
        let visited' := fun x => if x = v then true else visited x
        dfsLoop g fuel visited' ((v, g.neighbors v) :: (u, nbrs) :: rest) (order ++ [v])
      else
        dfsLoop g fuel visited ((u, nbrs) :: rest) order

/-- Upper bound on the number of `dfsLoop` iterations for a well-formed graph. -/
def dfsFuel (g : Graph) : Nat :=
  ((List.range g.nodeBound).map (fun u => (g.neighbors u).length + 2)).sum

/-- Executable preorder DFS on `Graph`, matching Graphina's `dfs` visitation order. -/
def dfs (g : Graph) (start : Nat) : List Nat :=
  if g.live start then
    let visited := fun x => x == start
    dfsLoop g (dfsFuel g) visited [(start, g.neighbors start)] [start]
  else
    []

/-- Executable preorder DFS on a `CsrGraph`. -/
def dfsCsr (c : CsrGraph) (start : Nat) : List Nat :=
  dfs c.toGraph start

/-! ### Fuel and State Invariants for `dfsLoop` -/

def stackCost (stack : List (Nat × List Nat)) : Nat :=
  (stack.map (fun p => p.2.length + 1)).sum

def unvisitedCost (g : Graph) (visited : Nat → Bool) : Nat :=
  ((List.range g.nodeBound).map (fun u =>
    if visited u then 0 else (g.neighbors u).length + 2)).sum

theorem unvisitedCost_set_true (g : Graph) (visited : Nat → Bool)
    {v : Nat} (hv_bnd : v < g.nodeBound) (hv_false : visited v = false) :
    unvisitedCost g (fun x => if x = v then true else visited x) +
      ((g.neighbors v).length + 2) = unvisitedCost g visited := by
  simp only [unvisitedCost]
  have hgen : ∀ (l : List Nat), l.Nodup → v ∈ l →
      (l.map (fun u => if (if u = v then true else visited u) then 0 else (g.neighbors u).length + 2)).sum +
        ((g.neighbors v).length + 2) =
      (l.map (fun u => if visited u then 0 else (g.neighbors u).length + 2)).sum := by
    intro l hnd hv_mem
    induction l with
    | nil => simp at hv_mem
    | cons a rest ih =>
        have hnd_cons := List.nodup_cons.mp hnd
        simp only [List.map_cons, List.sum_cons]
        rcases List.mem_cons.mp hv_mem with rfl | hrest
        · have hnot : ∀ x ∈ rest, x ≠ v := fun x hx heq => hnd_cons.1 (heq ▸ hx)
          have hmap : rest.map (fun u => if (if u = v then true else visited u) then 0 else (g.neighbors u).length + 2) =
              rest.map (fun u => if visited u then 0 else (g.neighbors u).length + 2) := by
            apply List.map_congr_left
            intro x hx
            simp [hnot x hx]
          rw [hmap]
          simp [hv_false]
          omega
        · have hne : a ≠ v := fun heq => hnd_cons.1 (heq ▸ hrest)
          have ih' := ih hnd_cons.2 hrest
          rw [ite_eq_right (fun h => absurd h hne)]
          omega
  exact hgen (List.range g.nodeBound) List.nodup_range (List.mem_range.mpr hv_bnd)

private theorem unvisitedCost_init (g : Graph) {start : Nat} (hstart_bnd : start < g.nodeBound) :
    unvisitedCost g (fun x => x == start) + ((g.neighbors start).length + 2) = dfsFuel g := by
  simp only [unvisitedCost, dfsFuel]
  have hgen : ∀ (l : List Nat), l.Nodup → start ∈ l →
      (l.map (fun u => if (u == start) then 0 else (g.neighbors u).length + 2)).sum +
        ((g.neighbors start).length + 2) =
      (l.map (fun u => (g.neighbors u).length + 2)).sum := by
    intro l hnd hmem
    induction l with
    | nil => simp at hmem
    | cons a rest ih =>
        have hnd_cons := List.nodup_cons.mp hnd
        simp only [List.map_cons, List.sum_cons]
        rcases List.mem_cons.mp hmem with rfl | hrest
        · have hnot : ∀ x ∈ rest, (x == start) = false := by
            intro x hx
            simp only [beq_eq_false_iff_ne]
            intro heq
            exact hnd_cons.1 (heq ▸ hx)
          have hmap : rest.map (fun u => if (u == start) then 0 else (g.neighbors u).length + 2) =
              rest.map (fun u => (g.neighbors u).length + 2) := by
            apply List.map_congr_left
            intro x hx
            simp [hnot x hx]
          rw [hmap]
          simp
          omega
        · have hne : (a == start) = false := by
            simp only [beq_eq_false_iff_ne]
            intro heq
            exact hnd_cons.1 (heq ▸ hrest)
          have ih' := ih hnd_cons.2 hrest
          rw [hne]
          simp only [Bool.false_eq_true, ↓reduceIte]
          omega
  exact hgen (List.range g.nodeBound) List.nodup_range (List.mem_range.mpr hstart_bnd)

private structure DfsStateInv (g : Graph) (start : Nat)
    (visited : Nat → Bool) (stack : List (Nat × List Nat)) (order : List Nat) : Prop where
  nodup : order.Nodup
  vis_iff : ∀ x, visited x = true ↔ x ∈ order
  live_of_ord : ∀ x ∈ order, g.live x = true
  start_mem : start ∈ order
  reach_of_ord : ∀ x ∈ order, g.Reachable start x
  stack_in_ord : ∀ p ∈ stack, p.1 ∈ order ∧ (∀ v ∈ p.2, v ∈ g.neighbors p.1)
  closed : ∀ u ∈ order, ∀ v, g.Edge u v → visited v = true ∨ ∃ nbrs, (u, nbrs) ∈ stack ∧ v ∈ nbrs

private theorem dfsLoop_spec {g : Graph} {start : Nat} (hwf : g.WellFormed) :
    ∀ (fuel : Nat) (visited : Nat → Bool) (stack : List (Nat × List Nat)) (order : List Nat),
      DfsStateInv g start visited stack order →
      unvisitedCost g visited + stackCost stack ≤ fuel →
      let res := dfsLoop g fuel visited stack order
      order.length ≤ res.length ∧
      (∀ i (hi : i < order.length), ∃ (hres : i < res.length), res[i]'hres = order[i]) ∧
      (∀ x, visited x = true → x ∈ res) ∧
      (∀ x ∈ res, g.Reachable start x) ∧
      res.Nodup ∧
      (∀ u ∈ res, ∀ v, g.Edge u v → v ∈ res) := by
  intro fuel
  induction fuel with
  | zero =>
      intro visited stack order hinv hfuel
      have hstack_nil : stack = [] := by
        cases stack with
        | nil => rfl
        | cons p _ =>
            simp only [stackCost, List.map_cons, List.sum_cons] at hfuel
            omega
      subst hstack_nil
      simp only [dfsLoop]
      refine ⟨Nat.le_refl _, ?_, ?_, hinv.reach_of_ord, hinv.nodup, ?_⟩
      · intro i hi; exact ⟨hi, trivial⟩
      · intro x hx; exact (hinv.vis_iff x).mp hx
      · intro u hu v he
        rcases hinv.closed u hu v he with hv | ⟨nbrs, hmem, _⟩
        · exact (hinv.vis_iff v).mp hv
        · simp at hmem
  | succ fuel ih =>
      intro visited stack order hinv hfuel
      cases stack with
      | nil =>
          simp only [dfsLoop]
          refine ⟨Nat.le_refl _, ?_, ?_, hinv.reach_of_ord, hinv.nodup, ?_⟩
          · intro i hi; exact ⟨hi, trivial⟩
          · intro x hx; exact (hinv.vis_iff x).mp hx
          · intro u hu v he
            rcases hinv.closed u hu v he with hv | ⟨nbrs, hmem, _⟩
            · exact (hinv.vis_iff v).mp hv
            · simp at hmem
      | cons top rest =>
          rcases top with ⟨u, nbrs⟩
          cases nbrs with
          | nil =>
              simp only [dfsLoop]
              have hinv' : DfsStateInv g start visited rest order := by
                refine ⟨hinv.nodup, hinv.vis_iff, hinv.live_of_ord, hinv.start_mem,
                  hinv.reach_of_ord, ?_, ?_⟩
                · intro p hp; exact hinv.stack_in_ord p (List.mem_cons_of_mem _ hp)
                · intro w hw v he
                  rcases hinv.closed w hw v he with hv | ⟨nbrs', hmem, hvm⟩
                  · exact Or.inl hv
                  · rcases List.mem_cons.mp hmem with heq | hrest
                    · cases heq; simp at hvm
                    · exact Or.inr ⟨nbrs', hrest, hvm⟩
              have hfuel' : unvisitedCost g visited + stackCost rest ≤ fuel := by
                change unvisitedCost g visited + (List.map (fun p => p.2.length + 1) rest).sum ≤ fuel
                simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hfuel
                omega
              exact ih visited rest order hinv' hfuel'
          | cons v rem =>
              simp only [dfsLoop]
              by_cases hcond : (g.live v && !visited v) = true
              · simp only [hcond, ↓reduceIte]
                have hv_live : g.live v = true := by
                  cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
                have hv_not_vis : visited v = false := by
                  cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
                have hv_not_ord : v ∉ order := by
                  intro hm
                  rw [← hinv.vis_iff v, hv_not_vis] at hm
                  contradiction
                have hu_ord : u ∈ order := (hinv.stack_in_ord (u, v :: rem) List.mem_cons_self).1
                have hv_nbr : v ∈ g.neighbors u :=
                  (hinv.stack_in_ord (u, v :: rem) List.mem_cons_self).2 v List.mem_cons_self
                have hu_live : g.live u = true := hinv.live_of_ord u hu_ord
                have hv_reach : g.Reachable start v :=
                  Reachable.step (hinv.reach_of_ord u hu_ord) ⟨hu_live, hv_nbr, hv_live⟩
                let visited' : Nat → Bool := fun x => if x = v then true else visited x
                have hinv' : DfsStateInv g start visited'
                    ((v, g.neighbors v) :: (u, rem) :: rest) (order ++ [v]) := by
                  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
                  · exact List.nodup_append.mpr ⟨hinv.nodup, List.nodup_singleton v,
                      fun a ha b hb hab => by simp at hb; subst hb hab; exact hv_not_ord ha⟩
                  · intro x
                    simp only [visited', List.mem_append, List.mem_singleton]
                    constructor
                    · intro hx
                      split at hx
                      · rename_i heq; subst heq; exact Or.inr rfl
                      · exact Or.inl ((hinv.vis_iff x).mp hx)
                    · rintro (hx | rfl)
                      · split
                        · rfl
                        · exact (hinv.vis_iff x).mpr hx
                      · simp
                  · intro x hx
                    rcases List.mem_append.mp hx with hx | hxs
                    · exact hinv.live_of_ord x hx
                    · simp only [List.mem_singleton] at hxs; subst hxs; exact hv_live
                  · exact List.mem_append.mpr (Or.inl hinv.start_mem)
                  · intro x hx
                    rcases List.mem_append.mp hx with hx | hxs
                    · exact hinv.reach_of_ord x hx
                    · simp only [List.mem_singleton] at hxs; subst hxs; exact hv_reach
                  · intro p hp
                    rcases List.mem_cons.mp hp with rfl | hp'
                    · exact ⟨List.mem_append.mpr (Or.inr (by simp)), fun _ h => h⟩
                    · rcases List.mem_cons.mp hp' with rfl | hp''
                      · refine ⟨List.mem_append.mpr (Or.inl hu_ord), fun x hx => ?_⟩
                        exact (hinv.stack_in_ord (u, v :: rem) List.mem_cons_self).2 x
                          (List.mem_cons_of_mem v hx)
                      · have hso := hinv.stack_in_ord p (List.mem_cons_of_mem _ hp'')
                        exact ⟨List.mem_append.mpr (Or.inl hso.1), hso.2⟩
                  · intro w hw x he
                    rcases List.mem_append.mp hw with hw_ord | hws
                    · rcases hinv.closed w hw_ord x he with hx_vis | ⟨nbrs', hmem, hxm⟩
                      · left
                        simp only [visited']
                        split
                        · rfl
                        · exact hx_vis
                      · rcases List.mem_cons.mp hmem with heq | hrest
                        · cases heq
                          rcases List.mem_cons.mp hxm with rfl | hx_rem
                          · left; simp [visited']
                          · right; exact ⟨rem, List.mem_cons_of_mem _ List.mem_cons_self, hx_rem⟩
                        · right
                          exact ⟨nbrs', List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hrest), hxm⟩
                    · simp only [List.mem_singleton] at hws
                      have hex : x ∈ g.neighbors v := hws ▸ he.2.1
                      rw [hws]
                      right
                      exact ⟨g.neighbors v, List.mem_cons_self, hex⟩
                have hcost : unvisitedCost g visited' +
                    stackCost ((v, g.neighbors v) :: (u, rem) :: rest) ≤ fuel := by
                  have hc := unvisitedCost_set_true g visited (hwf.1 v hv_live) hv_not_vis
                  change unvisitedCost g (fun x => if x = v then true else visited x) +
                    stackCost ((v, g.neighbors v) :: (u, rem) :: rest) ≤ fuel
                  simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hfuel ⊢
                  omega
                have hrec := ih visited' ((v, g.neighbors v) :: (u, rem) :: rest) (order ++ [v]) hinv' hcost
                rcases hrec with ⟨hlen, hpref, hvis_sub, hreach, hnodup, hclosed⟩
                dsimp only [visited'] at hlen hpref hvis_sub hreach hnodup hclosed
                refine ⟨by simp only [List.length_append, List.length_singleton] at hlen; omega, ?_, ?_, hreach, hnodup, hclosed⟩
                · intro i hi
                  have hi' : i < (order ++ [v]).length := by simp; omega
                  rcases hpref i hi' with ⟨hres, heq⟩
                  refine ⟨hres, ?_⟩
                  simpa [List.getElem_append_left hi] using heq
                · intro x hx
                  apply hvis_sub x
                  split
                  · rfl
                  · exact hx
              · have hcond_f : (g.live v && !visited v) = false := by
                  cases h : (g.live v && !visited v) <;> simp_all
                simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
                have hinv' : DfsStateInv g start visited ((u, rem) :: rest) order := by
                  refine ⟨hinv.nodup, hinv.vis_iff, hinv.live_of_ord, hinv.start_mem,
                    hinv.reach_of_ord, ?_, ?_⟩
                  · intro p hp
                    rcases List.mem_cons.mp hp with rfl | hp'
                    · refine ⟨(hinv.stack_in_ord (u, v :: rem) List.mem_cons_self).1, fun x hx => ?_⟩
                      exact (hinv.stack_in_ord (u, v :: rem) List.mem_cons_self).2 x
                        (List.mem_cons_of_mem v hx)
                    · exact hinv.stack_in_ord p (List.mem_cons_of_mem _ hp')
                  · intro w hw x he
                    rcases hinv.closed w hw x he with hx_vis | ⟨nbrs', hmem, hxm⟩
                    · exact Or.inl hx_vis
                    · rcases List.mem_cons.mp hmem with heq | hrest
                      · cases heq
                        rcases List.mem_cons.mp hxm with rfl | hx_rem
                        · left
                          cases h1 : g.live x <;> cases h2 : visited x <;> simp_all [he.2.2]
                        · right; exact ⟨rem, List.mem_cons_self, hx_rem⟩
                      · right; exact ⟨nbrs', List.mem_cons_of_mem _ hrest, hxm⟩
                have hcost : unvisitedCost g visited + stackCost ((u, rem) :: rest) ≤ fuel := by
                  simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hfuel ⊢
                  omega
                exact ih visited ((u, rem) :: rest) order hinv' hcost

private theorem dfsStateInv_init {g : Graph} {start : Nat} (hstart : g.live start = true) :
    DfsStateInv g start (fun x => x == start) [(start, g.neighbors start)] [start] where
  nodup := by simp
  vis_iff := by intro x; simp [beq_iff_eq]
  live_of_ord := by intro x hx; simp at hx; subst hx; exact hstart
  start_mem := by simp
  reach_of_ord := by intro x hx; simp at hx; subst hx; exact Reachable.refl hstart
  stack_in_ord := by
    intro p hp
    simp only [List.mem_singleton] at hp
    subst hp
    exact ⟨by simp, fun _ h => h⟩
  closed := by
    intro u hu v he
    simp only [List.mem_singleton] at hu
    subst hu
    exact Or.inr ⟨g.neighbors u, List.mem_cons_self, he.2.1⟩

theorem dfs_fuel_init {g : Graph} {start : Nat}
    (hwf : g.WellFormed) (hstart : g.live start = true) :
    unvisitedCost g (fun x => x == start) + stackCost [(start, g.neighbors start)] ≤ dfsFuel g := by
  have h := unvisitedCost_init g (hwf.1 start hstart)
  simp only [stackCost, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil]
  omega

/-! ### Main DFS Theorems -/

theorem dfsLoop_fuel_irrel {g : Graph} (hwf : g.WellFormed) :
    ∀ (f₁ f₂ : Nat) (visited : Nat → Bool) (stack : List (Nat × List Nat)) (order : List Nat),
      unvisitedCost g visited + stackCost stack ≤ f₁ →
      unvisitedCost g visited + stackCost stack ≤ f₂ →
      dfsLoop g f₁ visited stack order = dfsLoop g f₂ visited stack order := by
  intro f₁
  induction f₁ with
  | zero =>
      intro f₂ visited stack order hf1 _
      have hstack_nil : stack = [] := by
        cases stack with
        | nil => rfl
        | cons p _ =>
            simp only [stackCost, List.map_cons, List.sum_cons] at hf1
            omega
      subst hstack_nil
      cases f₂ <;> simp [dfsLoop]
  | succ f₁ ih =>
      intro f₂ visited stack order hf1 hf2
      cases stack with
      | nil =>
          cases f₂ <;> simp [dfsLoop]
      | cons top rest =>
          rcases top with ⟨u, nbrs⟩
          cases f₂ with
          | zero =>
              simp only [stackCost, List.map_cons, List.sum_cons] at hf2
              omega
          | succ f₂ =>
              cases nbrs with
              | nil =>
                  simp only [dfsLoop]
                  have hf1' : unvisitedCost g visited + stackCost rest ≤ f₁ := by
                    simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hf1 ⊢
                    omega
                  have hf2' : unvisitedCost g visited + stackCost rest ≤ f₂ := by
                    simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hf2 ⊢
                    omega
                  exact ih f₂ visited rest order hf1' hf2'
              | cons v rem =>
                  simp only [dfsLoop]
                  by_cases hcond : (g.live v && !visited v) = true
                  · simp only [hcond, ↓reduceIte]
                    have hv_live : g.live v = true := by
                      cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
                    have hv_not_vis : visited v = false := by
                      cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
                    have hc := unvisitedCost_set_true g visited (hwf.1 v hv_live) hv_not_vis
                    have hf1' : unvisitedCost g (fun x => if x = v then true else visited x) +
                        stackCost ((v, g.neighbors v) :: (u, rem) :: rest) ≤ f₁ := by
                      simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf1 ⊢
                      omega
                    have hf2' : unvisitedCost g (fun x => if x = v then true else visited x) +
                        stackCost ((v, g.neighbors v) :: (u, rem) :: rest) ≤ f₂ := by
                      simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf2 ⊢
                      omega
                    exact ih f₂ _ ((v, g.neighbors v) :: (u, rem) :: rest) (order ++ [v]) hf1' hf2'
                  · have hcond_f : (g.live v && !visited v) = false := by
                      cases h : (g.live v && !visited v) <;> simp_all
                    simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
                    have hf1' : unvisitedCost g visited + stackCost ((u, rem) :: rest) ≤ f₁ := by
                      simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf1 ⊢
                      omega
                    have hf2' : unvisitedCost g visited + stackCost ((u, rem) :: rest) ≤ f₂ := by
                      simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf2 ⊢
                      omega
                    exact ih f₂ visited ((u, rem) :: rest) order hf1' hf2'

/-- A missing or removed start node produces an empty traversal list. -/
theorem dfs_missing_start {g : Graph} {start : Nat} (h : g.live start = false) :
    dfs g start = [] := by
  simp [dfs, h]

/-- A live start node is the first element of `dfs g start`. -/
theorem dfs_head {g : Graph} {start : Nat} (hwf : g.WellFormed) (hstart : g.live start = true) :
    (dfs g start).head? = some start := by
  simp only [dfs, hstart, ↓reduceIte]
  have hrec := dfsLoop_spec hwf (dfsFuel g) _ [(start, g.neighbors start)] [start]
    (dfsStateInv_init hstart) (dfs_fuel_init hwf hstart)
  rcases hrec.2.1 0 (by simp) with ⟨hres_len, h0⟩
  cases hres : dfsLoop g (dfsFuel g) (fun x => x == start) [(start, g.neighbors start)] [start] with
  | nil =>
      rw [hres] at hres_len
      simp at hres_len
  | cons a rest =>
      simp only [hres, List.getElem_cons_zero] at h0
      rw [h0]
      rfl

/-- Every node returned by `dfs` is live. -/
theorem dfs_live {g : Graph} {start : Nat} (hwf : g.WellFormed) :
    ∀ v ∈ dfs g start, g.live v = true := by
  intro v hv
  by_cases hstart : g.live start = true
  · simp only [dfs, hstart, ↓reduceIte] at hv
    have hrec := dfsLoop_spec hwf (dfsFuel g) _ [(start, g.neighbors start)] [start]
      (dfsStateInv_init hstart) (dfs_fuel_init hwf hstart)
    exact (hrec.2.2.2.1 v hv).live_right
  · have hf : g.live start = false := Bool.eq_false_iff.mpr hstart
    rw [dfs_missing_start hf] at hv
    simp at hv

/-- `dfs` never visits any node more than once (even with self-loops, parallel edges, or cycles). -/
theorem dfs_nodup {g : Graph} {start : Nat} (hwf : g.WellFormed) :
    (dfs g start).Nodup := by
  by_cases hstart : g.live start = true
  · simp only [dfs, hstart, ↓reduceIte]
    have hrec := dfsLoop_spec hwf (dfsFuel g) _ [(start, g.neighbors start)] [start]
      (dfsStateInv_init hstart) (dfs_fuel_init hwf hstart)
    exact hrec.2.2.2.2.1
  · have hf : g.live start = false := Bool.eq_false_iff.mpr hstart
    rw [dfs_missing_start hf]
    exact List.nodup_nil

private theorem dfs_closed_reachable {g : Graph} {res : List Nat}
    (hclosed : ∀ u ∈ res, ∀ v, g.Edge u v → v ∈ res)
    {k u v : Nat} (hk : g.ReachableIn k u v) (hu : u ∈ res) : v ∈ res := by
  induction hk with
  | zero _ => exact hu
  | step _ he ih => exact hclosed _ (ih hu) _ he

/-- `dfs g start` contains exactly the nodes reachable from `start`. -/
theorem dfs_mem_iff_reachable {g : Graph} {start : Nat}
    (hwf : g.WellFormed) (hstart : g.live start = true) :
    ∀ v, v ∈ dfs g start ↔ g.Reachable start v := by
  simp only [dfs, hstart, ↓reduceIte]
  have hrec := dfsLoop_spec hwf (dfsFuel g) _ [(start, g.neighbors start)] [start]
    (dfsStateInv_init hstart) (dfs_fuel_init hwf hstart)
  rcases hrec with ⟨_, _, hvis_sub, hreach, _, hclosed⟩
  intro v
  constructor
  · intro hv
    exact hreach v hv
  · rintro ⟨k, hk⟩
    exact dfs_closed_reachable hclosed hk (hvis_sub start (by simp))

/-- `dfsCsr` contains exactly the nodes reachable from `start` in `c.toGraph`. -/
theorem dfsCsr_mem_iff_reachable {c : CsrGraph} {start : Nat}
    (hc : c.WellFormed) (hstart : c.toGraph.live start = true) :
    ∀ v, v ∈ dfsCsr c start ↔ c.toGraph.Reachable start v :=
  dfs_mem_iff_reachable (CsrGraph.toGraph_wellFormed hc) hstart

/-- `dfsCsr` never returns duplicate node indices. -/
theorem dfsCsr_nodup {c : CsrGraph} {start : Nat} (hc : c.WellFormed) :
    (dfsCsr c start).Nodup :=
  dfs_nodup (CsrGraph.toGraph_wellFormed hc)

end GraphinaVerification

end
