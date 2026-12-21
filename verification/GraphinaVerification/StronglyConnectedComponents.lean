module

public import GraphinaVerification.Graph
public import GraphinaVerification.Bfs
public import GraphinaVerification.Dfs

@[expose] public section

namespace GraphinaVerification

open Graph

/-! ### Pass 1: Postorder DFS Finish Order -/

/--
Fuel-bounded iterative postorder DFS loop over an explicit stack of `(node, remaining_neighbors)`
frames, appending nodes to `finish` as their frames are popped.
-/
def postorderDfsLoop (g : Graph) :
    Nat → (Nat → Bool) → List (Nat × List Nat) → List Nat → (Nat → Bool) × List Nat
  | 0, visited, _, finish => (visited, finish)
  | _ + 1, visited, [], finish => (visited, finish)
  | fuel + 1, visited, (u, []) :: rest, finish =>
      postorderDfsLoop g fuel visited rest (finish ++ [u])
  | fuel + 1, visited, (u, v :: nbrs) :: rest, finish =>
      if g.live v && !visited v then
        let visited' := fun x => if x = v then true else visited x
        postorderDfsLoop g fuel visited' ((v, g.neighbors v) :: (u, nbrs) :: rest) finish
      else
        postorderDfsLoop g fuel visited ((u, nbrs) :: rest) finish

/-- Outer loop for Pass 1 of Kosaraju's algorithm, collecting DFS postorder finish times. -/
def finishOrderAux (g : Graph) (visited : Nat → Bool) (finish : List Nat) :
    List Nat → (Nat → Bool) × List Nat
  | [] => (visited, finish)
  | u :: rest =>
      if g.live u && !visited u then
        let visited' := fun x => if x = u then true else visited x
        let (visited'', finish') :=
          postorderDfsLoop g (dfsFuel g) visited' [(u, g.neighbors u)] finish
        finishOrderAux g visited'' finish' rest
      else
        finishOrderAux g visited finish rest

/-- Executable Pass 1 of Kosaraju's algorithm on `Graph`. -/
def sccFinishOrder (g : Graph) : List Nat :=
  (finishOrderAux g (fun _ => false) [] (List.range g.nodeBound)).2

theorem unvisitedCost_le_dfsFuel (g : Graph) (visited : Nat → Bool) :
    unvisitedCost g visited ≤ dfsFuel g := by
  simp only [unvisitedCost, dfsFuel]
  have hgen : ∀ (l : List Nat),
      (l.map (fun u => if visited u then 0 else (g.neighbors u).length + 2)).sum ≤
      (l.map (fun u => (g.neighbors u).length + 2)).sum := by
    intro l
    induction l with
    | nil => simp
    | cons a rest ih =>
        simp only [List.map_cons, List.sum_cons]
        cases visited a <;> simp only [Bool.false_eq_true, ↓reduceIte] <;> omega
  exact hgen (List.range g.nodeBound)

theorem postorderDfsLoop_fuel_irrel {g : Graph} (hwf : g.WellFormed) :
    ∀ (f₁ f₂ : Nat) (visited : Nat → Bool) (stack : List (Nat × List Nat)) (finish : List Nat),
      unvisitedCost g visited + stackCost stack ≤ f₁ →
      unvisitedCost g visited + stackCost stack ≤ f₂ →
      postorderDfsLoop g f₁ visited stack finish = postorderDfsLoop g f₂ visited stack finish := by
  intro f₁
  induction f₁ with
  | zero =>
      intro f₂ visited stack finish hf1 _
      have hstack_nil : stack = [] := by
        cases stack with
        | nil => rfl
        | cons p _ =>
            simp only [stackCost, List.map_cons, List.sum_cons] at hf1
            omega
      subst hstack_nil
      cases f₂ <;> simp [postorderDfsLoop]
  | succ f₁ ih =>
      intro f₂ visited stack finish hf1 hf2
      cases stack with
      | nil =>
          cases f₂ <;> simp [postorderDfsLoop]
      | cons top rest =>
          rcases top with ⟨u, nbrs⟩
          cases f₂ with
          | zero =>
              simp only [stackCost, List.map_cons, List.sum_cons] at hf2
              omega
          | succ f₂ =>
              cases nbrs with
              | nil =>
                  simp only [postorderDfsLoop]
                  have hf1' : unvisitedCost g visited + stackCost rest ≤ f₁ := by
                    simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hf1 ⊢
                    omega
                  have hf2' : unvisitedCost g visited + stackCost rest ≤ f₂ := by
                    simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hf2 ⊢
                    omega
                  exact ih f₂ visited rest (finish ++ [u]) hf1' hf2'
              | cons v rem =>
                  simp only [postorderDfsLoop]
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
                    exact ih f₂ _ ((v, g.neighbors v) :: (u, rem) :: rest) finish hf1' hf2'
                  · have hcond_f : (g.live v && !visited v) = false := by
                      cases h : (g.live v && !visited v) <;> simp_all
                    simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
                    have hf1' : unvisitedCost g visited + stackCost ((u, rem) :: rest) ≤ f₁ := by
                      simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf1 ⊢
                      omega
                    have hf2' : unvisitedCost g visited + stackCost ((u, rem) :: rest) ≤ f₂ := by
                      simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf2 ⊢
                      omega
                    exact ih f₂ visited ((u, rem) :: rest) finish hf1' hf2'

/-! ### Pass 1 Invariant (Three-Color DFS) -/

private structure PostorderInv (g : Graph) (visited : Nat → Bool)
    (stack : List (Nat × List Nat)) (finish : List Nat) : Prop where
  finish_nodup : finish.Nodup
  stack_nodup : (stack.map Prod.fst).Nodup
  disj : ∀ x, x ∈ finish → x ∉ stack.map Prod.fst
  vis_iff : ∀ x, visited x = true ↔ x ∈ finish ∨ x ∈ stack.map Prod.fst
  live_vis : ∀ x, visited x = true → g.live x = true
  stack_nbrs : ∀ p ∈ stack, ∀ v ∈ p.2, v ∈ g.neighbors p.1
  stack_edge : ∀ i (hi : i + 1 < stack.length), g.Edge (stack[i + 1]).1 (stack[i]).1
  stack_scanned : ∀ u nbrs, (u, nbrs) ∈ stack → ∀ v, g.Edge u v → v ∈ nbrs ∨ visited v = true
  black_closed : ∀ b ∈ finish, ∀ y, g.Edge b y → y ∈ finish ∨ y ∈ stack.map Prod.fst
  black_inv : ∀ b ∈ finish, ∀ z, g.Reachable b z → z ∉ finish →
    ∃ a ∈ stack.map Prod.fst, g.Reachable b a ∧ g.Reachable a b ∧ g.Reachable a z
  kosaraju_inv : ∀ i (hi : i < finish.length) u,
    g.Reachable u finish[i] → ¬ g.Reachable finish[i] u →
    (∃ u', g.Reachable u u' ∧ g.Reachable u' u ∧ u' ∉ finish) ∨
    (∃ j, ∃ (_ : j < finish.length), i < j ∧ g.Reachable u finish[j] ∧ g.Reachable finish[j] u)

private theorem stack_reachable_top {g : Graph} {t : Nat} {nbrs : List Nat}
    {rest : List (Nat × List Nat)}
    (hstack : ∀ i (hi : i + 1 < ((t, nbrs) :: rest).length),
      g.Edge (((t, nbrs) :: rest)[i + 1]).1 (((t, nbrs) :: rest)[i]).1) :
    ∀ a ∈ rest.map Prod.fst, g.Reachable a t := by
  have hgen : ∀ (k : Nat) (hk : k < rest.length), g.Reachable rest[k].1 t := by
    intro k
    induction k with
    | zero =>
        intro hk
        have h0 := hstack 0 (by simp; omega)
        simp only [List.getElem_cons_succ, List.getElem_cons_zero] at h0
        exact Reachable.step (Reachable.refl h0.1) h0
    | succ k ih =>
        intro hk
        have ih' := ih (by omega)
        have hstep := hstack (k + 1) (by simp; omega)
        simp only [List.getElem_cons_succ] at hstep
        exact Reachable.trans (Reachable.step (Reachable.refl hstep.1) hstep) ih'
  intro a ha
  rcases List.mem_map.mp ha with ⟨p, hp, rfl⟩
  rcases List.mem_iff_getElem.mp hp with ⟨k, hk, rfl⟩
  exact hgen k hk

private theorem first_exit_to_gray {g : Graph} {finish : List Nat} {gray : List Nat}
    (hclosed : ∀ b ∈ finish, ∀ y, g.Edge b y → y ∈ finish ∨ y ∈ gray) :
    ∀ {k x z}, g.ReachableIn k x z → x ∈ finish → z ∉ finish →
      ∃ a ∈ gray, g.Reachable x a ∧ g.Reachable a z := by
  intro k
  induction k with
  | zero =>
      intro x z hr hx hz
      cases hr with
      | zero _ => exact absurd hx hz
  | succ k ih =>
      intro x z hr hx hz
      cases hr with
      | step hprev he =>
          rename_i w
          by_cases hw : w ∈ finish
          · rcases hclosed w hw z he with hz_f | hz_g
            · exact absurd hz_f hz
            · exact ⟨z, hz_g, Reachable.step ⟨k, hprev⟩ he, Reachable.refl he.2.2⟩
          · rcases ih hprev hx hw with ⟨a, ha, hxa, haw⟩
            exact ⟨a, ha, hxa, Reachable.step haw he⟩

private theorem postorderDfsLoop_spec {g : Graph} (hwf : g.WellFormed) :
    ∀ (fuel : Nat) (visited : Nat → Bool) (stack : List (Nat × List Nat)) (finish : List Nat),
      PostorderInv g visited stack finish →
      unvisitedCost g visited + stackCost stack ≤ fuel →
      let res := postorderDfsLoop g fuel visited stack finish
      PostorderInv g res.1 [] res.2 ∧
      (∀ x, visited x = true → res.1 x = true) ∧
      finish.length ≤ res.2.length ∧
      (∀ i (hi : i < finish.length), ∃ (hres : i < res.2.length), res.2[i]'hres = finish[i]) := by
  intro fuel
  induction fuel with
  | zero =>
      intro visited stack finish hinv hfuel
      have hstack_nil : stack = [] := by
        cases stack with
        | nil => rfl
        | cons p _ =>
            simp only [stackCost, List.map_cons, List.sum_cons] at hfuel
            omega
      subst hstack_nil
      simp only [postorderDfsLoop]
      exact ⟨hinv, fun _ h => h, Nat.le_refl _, fun i hi => ⟨hi, trivial⟩⟩
  | succ fuel ih =>
      intro visited stack finish hinv hfuel
      cases stack with
      | nil =>
          simp only [postorderDfsLoop]
          exact ⟨hinv, fun _ h => h, Nat.le_refl _, fun i hi => ⟨hi, trivial⟩⟩
      | cons top rest =>
          rcases top with ⟨t, nbrs⟩
          cases nbrs with
          | nil =>
              simp only [postorderDfsLoop]
              have ht_mem_stack : t ∈ ((t, ([] : List Nat)) :: rest).map Prod.fst :=
                List.mem_cons_self
              have ht_vis : visited t = true :=
                (hinv.vis_iff t).mpr (Or.inr ht_mem_stack)
              have ht_live : g.live t = true := hinv.live_vis t ht_vis
              have ht_not_fin : t ∉ finish := fun h => hinv.disj t h ht_mem_stack
              have hstack_nd := List.nodup_cons.mp hinv.stack_nodup
              have hrt : ∀ a ∈ rest.map Prod.fst, g.Reachable a t :=
                stack_reachable_top hinv.stack_edge
              let finish' := finish ++ [t]
              have hclosed' : ∀ b ∈ finish', ∀ y, g.Edge b y →
                  y ∈ finish' ∨ y ∈ rest.map Prod.fst := by
                intro b hb y he
                rcases List.mem_append.mp hb with hb_f | hb_t
                · rcases hinv.black_closed b hb_f y he with hy_f | hy_s
                  · exact Or.inl (List.mem_append.mpr (Or.inl hy_f))
                  · rcases List.mem_cons.mp hy_s with rfl | hy_r
                    · exact Or.inl (List.mem_append.mpr (Or.inr List.mem_cons_self))
                    · exact Or.inr hy_r
                · simp only [List.mem_singleton] at hb_t
                  subst hb_t
                  rcases hinv.stack_scanned b [] List.mem_cons_self y he with hy_nil | hy_v
                  · simp at hy_nil
                  · rcases (hinv.vis_iff y).mp hy_v with hy_f | hy_s
                    · exact Or.inl (List.mem_append.mpr (Or.inl hy_f))
                    · rcases List.mem_cons.mp hy_s with rfl | hy_r
                      · exact Or.inl (List.mem_append.mpr (Or.inr List.mem_cons_self))
                      · exact Or.inr hy_r
              have hbinv_t : ∀ z, g.Reachable t z → z ∉ finish' →
                  ∃ a ∈ rest.map Prod.fst, g.Reachable t a ∧ g.Reachable a t ∧ g.Reachable a z := by
                intro z ⟨k, hk⟩ hz
                rcases first_exit_to_gray hclosed' hk (List.mem_append.mpr (Or.inr List.mem_cons_self)) hz with
                  ⟨a, ha, hta, haz⟩
                exact ⟨a, ha, hta, hrt a ha, haz⟩
              have hinv' : PostorderInv g visited rest finish' := by
                refine ⟨?_, hstack_nd.2, ?_, ?_, hinv.live_vis, ?_, ?_, ?_, hclosed', ?_, ?_⟩
                · exact List.nodup_append.mpr ⟨hinv.finish_nodup, List.nodup_singleton t,
                    fun a ha b hb hab => by
                      simp only [List.mem_singleton] at hb
                      subst hb hab
                      exact ht_not_fin ha⟩
                · intro x hx hr
                  rcases List.mem_append.mp hx with hx_f | hx_t
                  · exact hinv.disj x hx_f (List.mem_cons_of_mem t hr)
                  · simp only [List.mem_singleton] at hx_t
                    subst hx_t
                    exact hstack_nd.1 hr
                · intro x
                  rw [hinv.vis_iff x]
                  simp only [finish', List.mem_append, List.map_cons, List.mem_cons]
                  tauto
                · intro p hp v hv
                  exact hinv.stack_nbrs p (List.mem_cons_of_mem _ hp) v hv
                · intro i hi
                  have h := hinv.stack_edge (i + 1) (by simp only [List.length_cons] at hi ⊢; omega)
                  simpa [List.getElem_cons_succ] using h
                · intro u nbrs hmem v he
                  exact hinv.stack_scanned u nbrs (List.mem_cons_of_mem _ hmem) v he
                · intro b hb z hbz hz
                  rcases List.mem_append.mp hb with hb_f | hb_t
                  · have hz_old : z ∉ finish := fun h => hz (List.mem_append.mpr (Or.inl h))
                    rcases hinv.black_inv b hb_f z hbz hz_old with ⟨a, ha_s, hba, hab, haz⟩
                    rcases List.mem_cons.mp ha_s with rfl | ha_r
                    · rcases hbinv_t z haz hz with ⟨a', ha', hta', ha't, ha'z⟩
                      exact ⟨a', ha', hba.trans hta', ha't.trans hab, ha'z⟩
                    · exact ⟨a, ha_r, hba, hab, haz⟩
                  · simp only [List.mem_singleton] at hb_t
                    subst hb_t
                    exact hbinv_t z hbz hz
                · intro i hi u hur hru
                  by_cases hil : i < finish.length
                  · have heq : finish'[i] = finish[i] := List.getElem_append_left hil
                    rw [heq] at hur hru
                    rcases hinv.kosaraju_inv i hil u hur hru with
                      ⟨u', huu', hu'u, hu'nf⟩ | ⟨j, hj, hij, huj, hju⟩
                    · by_cases hu't : u' = t
                      · subst hu't
                        right
                        refine ⟨finish.length, by simp [finish'], hil, ?_, ?_⟩
                        · simpa [finish'] using huu'
                        · simpa [finish'] using hu'u
                      · left
                        refine ⟨u', huu', hu'u, ?_⟩
                        intro hmem
                        rcases List.mem_append.mp hmem with h1 | h2
                        · exact hu'nf h1
                        · simp only [List.mem_singleton] at h2; exact hu't h2
                    · right
                      have hj' : j < finish'.length := by simp [finish']; omega
                      refine ⟨j, hj', hij, ?_, ?_⟩
                      · simpa [finish', List.getElem_append_left hj] using huj
                      · simpa [finish', List.getElem_append_left hj] using hju
                  · have hieq : i = finish.length := by simp [finish'] at hi; omega
                    subst hieq
                    have heq : finish'[finish.length] = t := by simp [finish']
                    rw [heq] at hur hru
                    by_cases huf : u ∈ finish
                    · rcases hinv.black_inv u huf t hur ht_not_fin with ⟨a, ha_s, hua, hau, _⟩
                      rcases List.mem_cons.mp ha_s with rfl | ha_r
                      · exact absurd hau hru
                      · left
                        refine ⟨a, hua, hau, ?_⟩
                        intro hmem
                        rcases List.mem_append.mp hmem with h1 | h2
                        · exact hinv.disj a h1 (List.mem_cons_of_mem t ha_r)
                        · simp only [List.mem_singleton] at h2
                          subst h2
                          exact hstack_nd.1 ha_r
                    · left
                      refine ⟨u, Reachable.refl hur.live_left, Reachable.refl hur.live_left, ?_⟩
                      intro hmem
                      rcases List.mem_append.mp hmem with h1 | h2
                      · exact huf h1
                      · simp only [List.mem_singleton] at h2
                        subst h2
                        exact hru (Reachable.refl hur.live_left)
              have hfuel' : unvisitedCost g visited + stackCost rest ≤ fuel := by
                simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hfuel ⊢
                omega
              rcases ih visited rest finish' hinv' hfuel' with ⟨h1, h2, h3, h4⟩
              refine ⟨h1, h2, by simp [finish'] at h3; omega, ?_⟩
              intro i hi
              have hi' : i < finish'.length := by simp [finish']; omega
              rcases h4 i hi' with ⟨hres, heq⟩
              exact ⟨hres, by simpa [finish', List.getElem_append_left hi] using heq⟩
          | cons v rem =>
              simp only [postorderDfsLoop]
              by_cases hcond : (g.live v && !visited v) = true
              · simp only [hcond, ↓reduceIte]
                have hv_live : g.live v = true := by
                  cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
                have hv_not_vis : visited v = false := by
                  cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
                have hv_not_fin : v ∉ finish := by
                  intro h
                  rw [(hinv.vis_iff v).mpr (Or.inl h)] at hv_not_vis
                  contradiction
                have hv_not_stack : v ∉ ((t, v :: rem) :: rest).map Prod.fst := by
                  intro h
                  rw [(hinv.vis_iff v).mpr (Or.inr h)] at hv_not_vis
                  contradiction
                have ht_vis : visited t = true :=
                  (hinv.vis_iff t).mpr (Or.inr List.mem_cons_self)
                have ht_live : g.live t = true := hinv.live_vis t ht_vis
                have hv_nbr : v ∈ g.neighbors t :=
                  hinv.stack_nbrs (t, v :: rem) List.mem_cons_self v List.mem_cons_self
                have htv : g.Edge t v := ⟨ht_live, hv_nbr, hv_live⟩
                let visited' : Nat → Bool := fun x => if x = v then true else visited x
                let stack' := (v, g.neighbors v) :: (t, rem) :: rest
                have hvis_sub : ∀ x, visited x = true → visited' x = true := by
                  intro x hx
                  simp only [visited']
                  split
                  · rfl
                  · exact hx
                have hinv' : PostorderInv g visited' stack' finish := by
                  refine ⟨hinv.finish_nodup, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, hinv.kosaraju_inv⟩
                  · simp only [stack', List.map_cons]
                    exact List.nodup_cons.mpr ⟨hv_not_stack, hinv.stack_nodup⟩
                  · intro x hx hr
                    simp only [stack', List.map_cons, List.mem_cons] at hr
                    rcases hr with rfl | hr'
                    · exact hv_not_fin hx
                    · exact hinv.disj x hx (by simp only [List.map_cons, List.mem_cons]; exact hr')
                  · intro x
                    simp only [visited', stack', List.map_cons, List.mem_cons]
                    split
                    · rename_i hxv; subst hxv; simp
                    · rename_i hxv
                      rw [hinv.vis_iff x]
                      simp only [List.map_cons, List.mem_cons]
                      constructor
                      · rintro (h | h)
                        · exact Or.inl h
                        · exact Or.inr (Or.inr h)
                      · rintro (h | (rfl | h))
                        · exact Or.inl h
                        · exact absurd rfl hxv
                        · exact Or.inr h
                  · intro x hx
                    simp only [visited'] at hx
                    split at hx
                    · rename_i hxv; subst hxv; exact hv_live
                    · exact hinv.live_vis x hx
                  · intro p hp w hw
                    rcases List.mem_cons.mp hp with rfl | hp'
                    · exact hw
                    · rcases List.mem_cons.mp hp' with rfl | hp''
                      · exact hinv.stack_nbrs (t, v :: rem) List.mem_cons_self w
                          (List.mem_cons_of_mem v hw)
                      · exact hinv.stack_nbrs p (List.mem_cons_of_mem _ hp'') w hw
                  · intro i hi
                    cases i with
                    | zero =>
                        simpa [stack'] using htv
                    | succ i =>
                        have h := hinv.stack_edge i (by simp only [stack', List.length_cons] at hi ⊢; omega)
                        cases i <;> simpa [stack'] using h
                  · intro u nbrs hmem w he
                    rcases List.mem_cons.mp hmem with h1 | h2
                    · cases h1
                      exact Or.inl he.2.1
                    · rcases List.mem_cons.mp h2 with h3 | h4
                      · cases h3
                        rcases hinv.stack_scanned t (v :: rem) List.mem_cons_self w he with hw_l | hw_v
                        · rcases List.mem_cons.mp hw_l with rfl | hw_rem
                          · right; simp [visited']
                          · exact Or.inl hw_rem
                        · right; exact hvis_sub w hw_v
                      · rcases hinv.stack_scanned u nbrs (List.mem_cons_of_mem _ h4) w he with hw_l | hw_v
                        · exact Or.inl hw_l
                        · right; exact hvis_sub w hw_v
                  · intro b hb y he
                    rcases hinv.black_closed b hb y he with hy_f | hy_s
                    · exact Or.inl hy_f
                    · right; exact List.mem_cons_of_mem v hy_s
                  · intro b hb z hbz hz
                    rcases hinv.black_inv b hb z hbz hz with ⟨a, ha, hba, hab, haz⟩
                    exact ⟨a, List.mem_cons_of_mem v ha, hba, hab, haz⟩
                have hc := unvisitedCost_set_true g visited (hwf.1 v hv_live) hv_not_vis
                have hfuel' : unvisitedCost g visited' + stackCost stack' ≤ fuel := by
                  change unvisitedCost g (fun x => if x = v then true else visited x) +
                    stackCost ((v, g.neighbors v) :: (t, rem) :: rest) ≤ fuel
                  simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hfuel ⊢
                  omega
                rcases ih visited' stack' finish hinv' hfuel' with ⟨h1, h2, h3, h4⟩
                refine ⟨h1, fun x hx => h2 x (hvis_sub x hx), h3, h4⟩
              · have hcond_f : (g.live v && !visited v) = false := by
                  cases h : (g.live v && !visited v) <;> simp_all
                simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
                have hinv' : PostorderInv g visited ((t, rem) :: rest) finish := by
                  refine ⟨hinv.finish_nodup, hinv.stack_nodup, hinv.disj, hinv.vis_iff,
                    hinv.live_vis, ?_, ?_, ?_, hinv.black_closed, hinv.black_inv, hinv.kosaraju_inv⟩
                  · intro p hp w hw
                    rcases List.mem_cons.mp hp with rfl | hp'
                    · exact hinv.stack_nbrs (t, v :: rem) List.mem_cons_self w
                        (List.mem_cons_of_mem v hw)
                    · exact hinv.stack_nbrs p (List.mem_cons_of_mem _ hp') w hw
                  · intro i hi
                    have h := hinv.stack_edge i (by simp only [List.length_cons] at hi ⊢; omega)
                    cases i <;> simpa using h
                  · intro u nbrs hmem w he
                    rcases List.mem_cons.mp hmem with h1 | h2
                    · cases h1
                      rcases hinv.stack_scanned t (v :: rem) List.mem_cons_self w he with hw_l | hw_v
                      · rcases List.mem_cons.mp hw_l with rfl | hw_rem
                        · right
                          cases h1 : g.live w <;> cases h2 : visited w <;> simp_all [he.2.2]
                        · exact Or.inl hw_rem
                      · exact Or.inr hw_v
                    · exact hinv.stack_scanned u nbrs (List.mem_cons_of_mem _ h2) w he
                have hfuel' : unvisitedCost g visited + stackCost ((t, rem) :: rest) ≤ fuel := by
                  simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hfuel ⊢
                  omega
                exact ih visited ((t, rem) :: rest) finish hinv' hfuel'

private theorem postorderInv_push_root {g : Graph} {visited : Nat → Bool} {finish : List Nat}
    {u : Nat} (hinv : PostorderInv g visited [] finish)
    (hu_live : g.live u = true) (hu_not_vis : visited u = false) :
    PostorderInv g (fun x => if x = u then true else visited x) [(u, g.neighbors u)] finish := by
  have hu_not_fin : u ∉ finish := by
    intro h
    rw [(hinv.vis_iff u).mpr (Or.inl h)] at hu_not_vis
    contradiction
  refine ⟨hinv.finish_nodup, by simp, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, hinv.kosaraju_inv⟩
  · intro x hx
    simp only [List.map_cons, List.map_nil, List.mem_singleton]
    intro hxu; subst hxu; exact hu_not_fin hx
  · intro x
    simp only [List.map_cons, List.map_nil, List.mem_singleton]
    split
    · rename_i hxu; subst hxu; simp
    · rename_i hxu; rw [hinv.vis_iff x]; simp [hxu]
  · intro x hx
    split at hx
    · rename_i hxu; subst hxu; exact hu_live
    · exact hinv.live_vis x hx
  · intro p hp v hv
    simp only [List.mem_singleton] at hp; subst hp; exact hv
  · intro i hi; simp at hi
  · intro w nbrs hmem v he
    simp only [List.mem_singleton] at hmem; cases hmem; exact Or.inl he.2.1
  · intro b hb y he
    rcases hinv.black_closed b hb y he with hy_f | hy_s
    · exact Or.inl hy_f
    · simp at hy_s
  · intro b hb z hbz hz
    rcases hinv.black_inv b hb z hbz hz with ⟨a, ha, _⟩
    simp at ha

private theorem finishOrderAux_spec {g : Graph} (hwf : g.WellFormed) :
    ∀ (nodes : List Nat) (visited : Nat → Bool) (finish : List Nat),
      PostorderInv g visited [] finish →
      let res := finishOrderAux g visited finish nodes
      PostorderInv g res.1 [] res.2 ∧
      (∀ x, visited x = true → res.1 x = true) ∧
      (∀ u ∈ nodes, g.live u = true → res.1 u = true) := by
  intro nodes
  induction nodes with
  | nil =>
      intro visited finish hinv
      simp only [finishOrderAux]
      exact ⟨hinv, fun _ h => h, fun _ h => by simp at h⟩
  | cons u rest ih =>
      intro visited finish hinv
      simp only [finishOrderAux]
      by_cases hcond : (g.live u && !visited u) = true
      · simp only [hcond, ↓reduceIte]
        have hu_live : g.live u = true := by
          cases h1 : g.live u <;> cases h2 : visited u <;> simp_all
        have hu_not_vis : visited u = false := by
          cases h1 : g.live u <;> cases h2 : visited u <;> simp_all
        let visited' : Nat → Bool := fun x => if x = u then true else visited x
        have hinv' := postorderInv_push_root hinv hu_live hu_not_vis
        have hc := unvisitedCost_set_true g visited (hwf.1 u hu_live) hu_not_vis
        have hle := unvisitedCost_le_dfsFuel g visited
        have hfuel : unvisitedCost g visited' + stackCost [(u, g.neighbors u)] ≤ dfsFuel g := by
          change unvisitedCost g (fun x => if x = u then true else visited x) +
            stackCost [(u, g.neighbors u)] ≤ dfsFuel g
          simp only [stackCost, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil]
          omega
        have hpost := postorderDfsLoop_spec hwf (dfsFuel g) visited' [(u, g.neighbors u)] finish hinv' hfuel
        rcases hpost with ⟨hinv_post, hvis_post, _, _⟩
        have ih' := ih _ _ hinv_post
        rcases ih' with ⟨hinv_end, hvis_end, hcov_rest⟩
        refine ⟨hinv_end, ?_, ?_⟩
        · intro x hx
          apply hvis_end
          apply hvis_post
          simp only [visited']
          split
          · rfl
          · exact hx
        · intro w hw hwl
          rcases List.mem_cons.mp hw with rfl | hw_rest
          · exact hvis_end _ (hvis_post _ (by simp [visited']))
          · exact hcov_rest w hw_rest hwl
      · have hcond_f : (g.live u && !visited u) = false := by
          cases h : (g.live u && !visited u) <;> simp_all
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        rcases ih visited finish hinv with ⟨hinv_end, hvis_end, hcov_rest⟩
        refine ⟨hinv_end, hvis_end, ?_⟩
        intro w hw hwl
        rcases List.mem_cons.mp hw with rfl | hw_rest
        · apply hvis_end
          cases hvu : visited w
          · exfalso; simp [hwl, hvu] at hcond_f
          · rfl
        · exact hcov_rest w hw_rest hwl

private theorem postorderInv_init {g : Graph} : PostorderInv g (fun _ => false) [] [] where
  finish_nodup := List.nodup_nil
  stack_nodup := List.nodup_nil
  disj := fun _ h => by simp at h
  vis_iff := fun _ => by simp
  live_vis := fun _ h => by simp at h
  stack_nbrs := fun _ h => by simp at h
  stack_edge := fun _ hi => by simp at hi
  stack_scanned := fun _ _ h => by simp at h
  black_closed := fun _ h => by simp at h
  black_inv := fun _ h => by simp at h
  kosaraju_inv := fun _ hi => by simp at hi

theorem sccFinishOrder_nodup {g : Graph} (hwf : g.WellFormed) :
    (sccFinishOrder g).Nodup :=
  (finishOrderAux_spec hwf (List.range g.nodeBound) (fun _ => false) [] postorderInv_init).1.finish_nodup

theorem sccFinishOrder_mem_iff_live {g : Graph} (hwf : g.WellFormed) :
    ∀ u, u ∈ sccFinishOrder g ↔ g.live u = true := by
  have hspec := finishOrderAux_spec hwf (List.range g.nodeBound) (fun _ => false) [] postorderInv_init
  rcases hspec with ⟨hinv, _, hcov⟩
  intro u
  constructor
  · intro hu
    exact hinv.live_vis u ((hinv.vis_iff u).mpr (Or.inl hu))
  · intro hu
    have hvis := hcov u (List.mem_range.mpr (hwf.1 u hu)) hu
    rcases (hinv.vis_iff u).mp hvis with h | h
    · exact h
    · simp at h

private theorem mem_reverse_split_left {α : Type _} {xs l₁ l₂ : List α} {r : α}
    (hrev : xs.reverse = l₁ ++ r :: l₂) :
    ∃ i, ∃ (hi : i < xs.length), xs[i]'hi = r ∧
      ∀ j (hj : j < xs.length), i < j → xs[j]'hj ∈ l₁ := by
  have hlen : l₁.length < xs.reverse.length := by rw [hrev]; simp
  have hlen' : l₁.length < xs.length := by simpa using hlen
  let i := xs.length - 1 - l₁.length
  have hi : i < xs.length := by omega
  refine ⟨i, hi, ?_, ?_⟩
  · have h1 : xs[i]'hi = xs.reverse[l₁.length]'hlen := by
      rw [List.getElem_reverse]
    rw [h1]
    simp [hrev]
  · intro j hj hij
    let k := xs.length - 1 - j
    have hk : k < l₁.length := by omega
    have hk_rev : k < xs.reverse.length := by rw [hrev]; simp; omega
    have h1 : xs[j]'hj = xs.reverse[k]'hk_rev := by
      rw [List.getElem_reverse]
      congr 1
      omega
    have h2 : xs.reverse[k]'hk_rev = l₁[k]'hk := by
      simp [hrev, List.getElem_append_left hk]
    rw [h1, h2]
    exact List.getElem_mem hk

/--
Key Kosaraju ordering property: in `(sccFinishOrder g).reverse = l₁ ++ r :: l₂`,
if `u` can reach `r` but `r` cannot reach `u`, then some node `u'` in `u`'s SCC appears in `l₁`.
-/
theorem sccFinishOrder_reverse_order {g : Graph} (hwf : g.WellFormed)
    {l₁ l₂ : List Nat} {r u : Nat}
    (hrev : (sccFinishOrder g).reverse = l₁ ++ r :: l₂)
    (hur : g.Reachable u r) (hru : ¬ g.Reachable r u) :
    ∃ u' ∈ l₁, g.Reachable u u' ∧ g.Reachable u' u := by
  have hspec := finishOrderAux_spec hwf (List.range g.nodeBound) (fun _ => false) [] postorderInv_init
  have hinv := hspec.1
  rcases mem_reverse_split_left hrev with ⟨i, hi, hir, hgt⟩
  have hur' : g.Reachable u (sccFinishOrder g)[i] := by rw [hir]; exact hur
  have hru' : ¬ g.Reachable (sccFinishOrder g)[i] u := by rw [hir]; exact hru
  rcases hinv.kosaraju_inv i hi u hur' hru' with
    ⟨u', huu', _, hu'nf⟩ | ⟨j, hj, hij, huj, hju⟩
  · exfalso
    exact hu'nf ((sccFinishOrder_mem_iff_live hwf u').mpr huu'.live_right)
  · exact ⟨(sccFinishOrder g)[j], hgt j hj hij, huj, hju⟩

/-! ### Pass 2: Reverse-Graph BFS Collection -/

/-- Outer loop for Pass 2 of Kosaraju's algorithm, collecting SCCs via BFS on `gRev`. -/
def sccCollectAux (gRev : Graph) :
    List Nat → (Nat → Bool) → List (List Nat) → List (List Nat)
  | [], _, acc => acc
  | root :: rest, assigned, acc =>
      if gRev.live root && !assigned root then
        let assigned0 := fun x => if x = root then true else assigned x
        let comp := bfsLoop gRev gRev.nodeBound assigned0 [root] []
        let assigned' := fun x => assigned x || comp.elem x
        sccCollectAux gRev rest assigned' (acc ++ [comp])
      else
        sccCollectAux gRev rest assigned acc

/-- Executable Kosaraju strongly connected components on `(g, gRev)`. -/
def stronglyConnectedComponents (g gRev : Graph) : List (List Nat) :=
  sccCollectAux gRev (sccFinishOrder g).reverse (fun _ => false) []

/-- Executable Kosaraju strongly connected components on `(c, cRev)`. -/
def stronglyConnectedComponentsCsr (c cRev : CsrGraph) : List (List Nat) :=
  stronglyConnectedComponents c.toGraph cRev.toGraph

/-! ### Pass 2 Correctness Proofs -/

private theorem enqueueNeighbors_avoiding_or (g : Graph) (nbrs : List Nat)
    (avoid vis : Nat → Bool) (acc : List Nat) :
    let r1 := enqueueNeighbors g nbrs (fun x => avoid x || vis x) acc
    let r2 := enqueueNeighbors g nbrs (fun x => avoid x || vis x) acc
    r1 = r2 := rfl

private theorem nodup_length_le_bound :
    ∀ (l : List Nat) (b : Nat), l.Nodup → (∀ x ∈ l, x < b) → l.length ≤ b := by
  intro l b hnodup hlt
  induction b generalizing l with
  | zero =>
      cases l with
      | nil => simp
      | cons a _ => exact absurd (hlt a (by simp)) (Nat.not_lt_zero a)
  | succ b ih =>
      by_cases hb : b ∈ l
      · have hsplit := List.mem_iff_append.mp hb
        rcases hsplit with ⟨l₁, l₂, rfl⟩
        have hnodup' : (l₁ ++ l₂).Nodup := by
          have := List.nodup_append.mp hnodup
          have h1 : l₁.Nodup := this.1
          have h2 : l₂.Nodup := (List.nodup_cons.mp this.2.1).2
          refine List.nodup_append.mpr ⟨h1, h2, ?_⟩
          intro x hx₁ y hx₂ hxy
          subst hxy
          exact this.2.2 x hx₁ x (by simp [hx₂]) rfl
        have hb₁ : b ∉ l₁ := by
          have := List.nodup_append.mp hnodup
          intro hmem
          exact this.2.2 b hmem b (by simp) rfl
        have hb₂ : b ∉ l₂ := (List.nodup_cons.mp (List.nodup_append.mp hnodup).2.1).1
        have hlt' : ∀ x ∈ l₁ ++ l₂, x < b := by
          intro x hx
          have hx' : x < b + 1 := hlt x (by
            rcases List.mem_append.mp hx with h₁ | h₂
            · exact List.mem_append.mpr (Or.inl h₁)
            · exact List.mem_append.mpr (Or.inr (List.mem_cons_of_mem b h₂)))
          have hne : x ≠ b := by
            rintro rfl
            rcases List.mem_append.mp hx with h₁ | h₂
            · exact hb₁ h₁
            · exact hb₂ h₂
          omega
        have hlen := ih (l₁ ++ l₂) hnodup' hlt'
        simp only [List.length_append, List.length_cons] at hlen ⊢
        omega
      · have hlt' : ∀ x ∈ l, x < b := by
          intro x hx
          have hx' := hlt x hx
          have hne : x ≠ b := fun h => hb (h ▸ hx)
          omega
        exact Nat.le_trans (ih l hnodup hlt') (Nat.le_succ b)

private theorem mem_enqueueNeighbors_acc (g : Graph) (nbrs : List Nat) (vis : Nat → Bool)
    (acc : List Nat) : ∀ x ∈ acc, x ∈ (enqueueNeighbors g nbrs vis acc).2 := by
  induction nbrs generalizing vis acc with
  | nil => intro x hx; exact hx
  | cons v rest ih =>
      intro x hx
      simp only [enqueueNeighbors]
      split
      · exact ih _ _ x (List.mem_append.mpr (Or.inl hx))
      · exact ih _ _ x hx

private theorem enqueueNeighbors_avoiding_spec (g : Graph)
    (nbrs : List Nat) (avoid vis : Nat → Bool) (acc : List Nat)
    (hacc : ∀ x ∈ acc, avoid x = false)
    (hacc_nodup : acc.Nodup)
    (hacc_vis : ∀ x ∈ acc, vis x = true)
    (hvis_avoid : ∀ x, avoid x = true → vis x = true) :
    let r := enqueueNeighbors g nbrs vis acc
    (∀ x ∈ r.2, x ∈ acc ∨ (x ∈ nbrs ∧ g.live x = true ∧ vis x = false)) ∧
    (∀ x ∈ r.2, avoid x = false) ∧
    r.2.Nodup ∧
    (∀ x ∈ r.2, r.1 x = true) ∧
    (∀ x, r.1 x = true ↔ vis x = true ∨ (x ∈ r.2 ∧ x ∉ acc)) ∧
    (∀ x, r.1 x = true ↔ vis x = true ∨ (x ∈ nbrs ∧ g.live x = true)) ∧
    (∀ x, avoid x = true → r.1 x = true) := by
  induction nbrs generalizing vis acc with
  | nil =>
      simp only [enqueueNeighbors, List.not_mem_nil, false_and, or_false]
      exact ⟨fun _ h => h, hacc, hacc_nodup, hacc_vis,
        fun x => ⟨fun hx => Or.inl hx, by rintro (hx | ⟨h1, h2⟩); exact hx; exact absurd h1 h2⟩,
        fun _ => trivial, hvis_avoid⟩
  | cons v rest ih =>
      simp only [enqueueNeighbors]
      by_cases hcond : (g.live v && !vis v) = true
      · simp only [hcond, ↓reduceIte]
        have hv_live : g.live v = true := by
          cases h1 : g.live v <;> cases h2 : vis v <;> simp_all
        have hv_not_vis : vis v = false := by
          cases h1 : g.live v <;> cases h2 : vis v <;> simp_all
        have hv_not_acc : v ∉ acc := by
          intro h
          rw [hacc_vis v h] at hv_not_vis
          contradiction
        have hv_not_avoid : avoid v = false := by
          cases ha : avoid v
          · rfl
          · exfalso; rw [hvis_avoid v ha] at hv_not_vis; contradiction
        let vis' : Nat → Bool := fun x => if x = v then true else vis x
        have hacc' : ∀ x ∈ acc ++ [v], avoid x = false := by
          intro x hx
          rcases List.mem_append.mp hx with h1 | h2
          · exact hacc x h1
          · simp only [List.mem_singleton] at h2; subst h2; exact hv_not_avoid
        have hacc_nd' : (acc ++ [v]).Nodup :=
          List.nodup_append.mpr ⟨hacc_nodup, List.nodup_singleton v,
            fun a ha b hb hab => by simp at hb; subst hb hab; exact hv_not_acc ha⟩
        have hacc_vis' : ∀ x ∈ acc ++ [v], vis' x = true := by
          intro x hx
          simp only [vis']
          rcases List.mem_append.mp hx with h1 | h2
          · split
            · rfl
            · exact hacc_vis x h1
          · simp only [List.mem_singleton] at h2; subst h2; simp
        have hvis_avoid' : ∀ x, avoid x = true → vis' x = true := by
          intro x hx
          simp only [vis']
          split
          · rfl
          · exact hvis_avoid x hx
        rcases ih vis' (acc ++ [v]) hacc' hacc_nd' hacc_vis' hvis_avoid' with
          ⟨h1, h2, hnd, hr_vis, hr_iff1, hr_iff2, h4⟩
        refine ⟨?_, h2, hnd, hr_vis, ?_, ?_, h4⟩
        · intro x hx
          rcases h1 x hx with hx_acc | ⟨hx_rest, hxl, hxv⟩
          · rcases List.mem_append.mp hx_acc with h | h
            · exact Or.inl h
            · simp only [List.mem_singleton] at h; subst h
              exact Or.inr ⟨List.mem_cons_self, hv_live, hv_not_vis⟩
          · by_cases hxv_eq : x = v
            · subst hxv_eq
              exact Or.inr ⟨List.mem_cons_self, hv_live, hv_not_vis⟩
            · have hvis_x : vis x = false := by
                simp only [vis', hxv_eq, ↓reduceIte] at hxv
                exact hxv
              exact Or.inr ⟨List.mem_cons_of_mem v hx_rest, hxl, hvis_x⟩
        · intro x
          rw [hr_iff1 x]
          simp only [vis', List.mem_append, List.mem_singleton]
          by_cases hxv : x = v
          · subst hxv
            constructor
            · intro _; right
              exact ⟨mem_enqueueNeighbors_acc g rest vis' (acc ++ [x]) x
                (List.mem_append.mpr (Or.inr List.mem_cons_self)), hv_not_acc⟩
            · rintro (h | _)
              · rw [h] at hv_not_vis; contradiction
              · left; simp
          · constructor
            · rintro (h | ⟨hm, hnot⟩)
              · simp [hxv] at h; exact Or.inl h
              · exact Or.inr ⟨hm, fun ha => hnot (Or.inl ha)⟩
            · rintro (h | ⟨hm, hnot⟩)
              · left; simp [hxv, h]
              · right; exact ⟨hm, fun ha => by rcases ha with ha | rfl; exact hnot ha; exact hxv rfl⟩
        · intro x
          rw [hr_iff2 x]
          simp only [vis', List.mem_cons]
          by_cases hxv : x = v
          · subst hxv; simp [hv_live]
          · simp [hxv]
      · have hcond_f : (g.live v && !vis v) = false := by
          cases h : (g.live v && !vis v) <;> simp_all
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        rcases ih vis acc hacc hacc_nodup hacc_vis hvis_avoid with
          ⟨h1, h2, hnd, hr_vis, hr_iff1, hr_iff2, h4⟩
        refine ⟨?_, h2, hnd, hr_vis, hr_iff1, ?_, h4⟩
        · intro x hx
          rcases h1 x hx with h | ⟨hx_r, hxl, hxv⟩
          · exact Or.inl h
          · exact Or.inr ⟨List.mem_cons_of_mem v hx_r, hxl, hxv⟩
        · intro x
          rw [hr_iff2 x]
          simp only [List.mem_cons]
          constructor
          · rintro (h | ⟨h, hl⟩)
            · exact Or.inl h
            · exact Or.inr ⟨Or.inr h, hl⟩
          · rintro (h | ⟨rfl | h, hl⟩)
            · exact Or.inl h
            · left
              cases h1 : g.live x <;> cases h2 : vis x <;> simp_all
            · exact Or.inr ⟨h, hl⟩

structure BfsAvoidInv (g : Graph) (root : Nat) (avoid vis : Nat → Bool)
    (queue order : List Nat) : Prop where
  nodup : (order ++ queue).Nodup
  root_mem : root ∈ order ∨ root ∈ queue
  avoid_sub : ∀ x, avoid x = true → vis x = true
  avoid_closed : ∀ u v, g.Edge u v → avoid u = true → avoid v = true
  vis_iff : ∀ x, vis x = true ↔ avoid x = true ∨ x ∈ order ∨ x ∈ queue
  order_not_avoid : ∀ x ∈ order, avoid x = false
  queue_not_avoid : ∀ x ∈ queue, avoid x = false
  reach_mem : ∀ x, (x ∈ order ∨ x ∈ queue) → g.Reachable root x
  order_closed : ∀ u ∈ order, ∀ v, g.Edge u v → vis v = true

theorem bfsLoop_avoiding_spec {g : Graph} {root : Nat}
    (hwf : g.WellFormed) (avoid : Nat → Bool)
    (havoid_closed : ∀ u v, g.Edge u v → avoid u = true → avoid v = true) :
    ∀ (fuel : Nat) (vis : Nat → Bool) (queue order : List Nat),
      BfsAvoidInv g root avoid vis queue order →
      g.nodeBound - order.length ≤ fuel →
      let res := bfsLoop g fuel vis queue order
      res.Nodup ∧
      (∀ x ∈ res, avoid x = false) ∧
      (∀ x ∈ res, g.Reachable root x) ∧
      (∀ v, g.Reachable root v → avoid v = false → v ∈ res) ∧
      (∀ i (hi : i < order.length), ∃ (hres : i < res.length), res[i]'hres = order[i]) := by
  intro fuel
  induction fuel with
  | zero =>
      intro vis queue order hinv hfuel
      have hqueue_nil : queue = [] := by
        cases queue with
        | nil => rfl
        | cons q rest =>
            have hlt : ∀ x ∈ order ++ q :: rest, x < g.nodeBound := by
              intro x hx
              have hr := hinv.reach_mem x (by simpa [List.mem_append] using hx)
              exact hwf.1 x hr.live_right
            have hle := nodup_length_le_bound (order ++ q :: rest) g.nodeBound hinv.nodup hlt
            simp only [List.length_append, List.length_cons] at hle
            omega
      subst hqueue_nil
      simp only [bfsLoop]
      refine ⟨(List.nodup_append.mp hinv.nodup).1, hinv.order_not_avoid, ?_, ?_, ?_⟩
      · intro x hx; exact hinv.reach_mem x (Or.inl hx)
      · intro v ⟨k, hk⟩ hv_na
        induction k generalizing v with
        | zero =>
            cases hk with
            | zero _ =>
                rcases hinv.root_mem with hr | hr
                · exact hr
                · simp at hr
        | succ k ih =>
            cases hk with
            | step hprev he =>
                rename_i w
                have hw_na : avoid w = false := by
                  cases haw : avoid w
                  · rfl
                  · exfalso
                    have hav := havoid_closed w v he haw
                    rw [hav] at hv_na
                    contradiction
                have hw_ord : w ∈ order := ih _ hprev hw_na
                have hv_vis : vis v = true := hinv.order_closed w hw_ord v he
                rcases (hinv.vis_iff v).mp hv_vis with h1 | h2 | h3
                · rw [h1] at hv_na; contradiction
                · exact h2
                · simp at h3
      · intro i hi; exact ⟨hi, trivial⟩
  | succ fuel ih =>
      intro vis queue order hinv hfuel
      cases queue with
      | nil =>
          simp only [bfsLoop]
          refine ⟨(List.nodup_append.mp hinv.nodup).1, hinv.order_not_avoid, ?_, ?_, ?_⟩
          · intro x hx; exact hinv.reach_mem x (Or.inl hx)
          · intro v ⟨k, hk⟩ hv_na
            induction k generalizing v with
            | zero =>
                cases hk with
                | zero _ =>
                    rcases hinv.root_mem with hr | hr
                    · exact hr
                    · simp at hr
            | succ k ihk =>
                cases hk with
                | step hprev he =>
                    rename_i w
                    have hw_na : avoid w = false := by
                      cases haw : avoid w
                      · rfl
                      · exfalso
                        have hav := havoid_closed w v he haw
                        rw [hav] at hv_na
                        contradiction
                    have hw_ord : w ∈ order := ihk _ hprev hw_na
                    have hv_vis : vis v = true := hinv.order_closed w hw_ord v he
                    rcases (hinv.vis_iff v).mp hv_vis with h1 | h2 | h3
                    · rw [h1] at hv_na; contradiction
                    · exact h2
                    · simp at h3
          · intro i hi; exact ⟨hi, trivial⟩
      | cons u qtail =>
          simp only [bfsLoop]
          have henq := enqueueNeighbors_avoiding_spec g (g.neighbors u) avoid vis []
            (fun _ h => by simp at h) List.nodup_nil (fun _ h => by simp at h) hinv.avoid_sub
          rcases henq with ⟨henq_sub, henq_na, henq_nd, henq_vis, henq_iff1, henq_iff2, henq_av⟩
          let vis' := (enqueueNeighbors g (g.neighbors u) vis []).1
          let added := (enqueueNeighbors g (g.neighbors u) vis []).2
          have hu_live : g.live u = true :=
            (hinv.reach_mem u (Or.inr List.mem_cons_self)).live_right
          have hu_na : avoid u = false := hinv.queue_not_avoid u List.mem_cons_self
          have hu_reach : g.Reachable root u := hinv.reach_mem u (Or.inr List.mem_cons_self)
          have hadded_disj : ∀ x ∈ order ++ u :: qtail, x ∉ added := by
            intro x hx hx_add
            rcases henq_sub x hx_add with h | ⟨_, _, hxv⟩
            · simp at h
            · have hvis_x : vis x = true :=
                (hinv.vis_iff x).mpr (Or.inr (by simpa [List.mem_append] using hx))
              rw [hvis_x] at hxv
              contradiction
          have hnodup' : ((order ++ [u]) ++ (qtail ++ added)).Nodup := by
            have h1 : (order ++ u :: qtail).Nodup := hinv.nodup
            have hord_nd : order.Nodup := (List.nodup_append.mp h1).1
            have huq_nd : (u :: qtail).Nodup := (List.nodup_append.mp h1).2.1
            have hq_nd : qtail.Nodup := (List.nodup_cons.mp huq_nd).2
            have hu_not_q : u ∉ qtail := (List.nodup_cons.mp huq_nd).1
            have hdisj_oq := (List.nodup_append.mp h1).2.2
            have hord_u_nd : (order ++ [u]).Nodup :=
              List.nodup_append.mpr ⟨hord_nd, List.nodup_singleton u,
                fun a ha b hb hab => by simp at hb; subst hb hab; exact hdisj_oq a ha a List.mem_cons_self rfl⟩
            have hq_add_nd : (qtail ++ added).Nodup :=
              List.nodup_append.mpr ⟨hq_nd, henq_nd,
                fun a ha b hb hab => by
                  subst hab
                  exact hadded_disj a (List.mem_append.mpr (Or.inr (List.mem_cons_of_mem u ha))) hb⟩
            refine List.nodup_append.mpr ⟨hord_u_nd, hq_add_nd, ?_⟩
            intro a ha b hb hab
            subst hab
            rcases List.mem_append.mp hb with hb_q | hb_add
            · rcases List.mem_append.mp ha with ha_o | ha_u
              · exact hdisj_oq a ha_o a (List.mem_cons_of_mem u hb_q) rfl
              · simp only [List.mem_singleton] at ha_u; subst ha_u; exact hu_not_q hb_q
            · exact hadded_disj a (by
                rcases List.mem_append.mp ha with ha_o | ha_u
                · exact List.mem_append.mpr (Or.inl ha_o)
                · simp only [List.mem_singleton] at ha_u; subst ha_u
                  exact List.mem_append.mpr (Or.inr List.mem_cons_self)) hb_add
          have hinv' : BfsAvoidInv g root avoid vis' (qtail ++ added) (order ++ [u]) := by
            refine ⟨hnodup', ?_, henq_av, havoid_closed, ?_, ?_, ?_, ?_, ?_⟩
            · rcases hinv.root_mem with hr | hr
              · exact Or.inl (List.mem_append.mpr (Or.inl hr))
              · rcases List.mem_cons.mp hr with rfl | hr_q
                · exact Or.inl (List.mem_append.mpr (Or.inr List.mem_cons_self))
                · exact Or.inr (List.mem_append.mpr (Or.inl hr_q))
            · intro x
              rw [henq_iff1 x, hinv.vis_iff x]
              simp only [List.mem_append, List.mem_cons, List.not_mem_nil,
                not_false_eq_true, and_true]
              tauto
            · intro x hx
              rcases List.mem_append.mp hx with hx_o | hx_u
              · exact hinv.order_not_avoid x hx_o
              · simp only [List.mem_singleton] at hx_u; subst hx_u; exact hu_na
            · intro x hx
              rcases List.mem_append.mp hx with hx_q | hx_add
              · exact hinv.queue_not_avoid x (List.mem_cons_of_mem u hx_q)
              · exact henq_na x hx_add
            · intro x hx
              rcases hx with hx_ou | hx_qa
              · rcases List.mem_append.mp hx_ou with hx_o | hx_u
                · exact hinv.reach_mem x (Or.inl hx_o)
                · simp only [List.mem_singleton] at hx_u; subst hx_u; exact hu_reach
              · rcases List.mem_append.mp hx_qa with hx_q | hx_add
                · exact hinv.reach_mem x (Or.inr (List.mem_cons_of_mem u hx_q))
                · rcases henq_sub x hx_add with h | ⟨hx_nbr, hx_live, _⟩
                  · simp at h
                  · exact Reachable.step hu_reach ⟨hu_live, hx_nbr, hx_live⟩
            · intro w hw v he
              rcases List.mem_append.mp hw with hw_o | hw_u
              · exact (henq_iff1 v).mpr (Or.inl (hinv.order_closed w hw_o v he))
              · simp only [List.mem_singleton] at hw_u; subst hw_u
                exact (henq_iff2 v).mpr (Or.inr ⟨he.2.1, he.2.2⟩)
          have hfuel' : g.nodeBound - (order ++ [u]).length ≤ fuel := by
            simp only [List.length_append, List.length_singleton]
            omega
          rcases ih vis' (qtail ++ added) (order ++ [u]) hinv' hfuel' with
            ⟨h1, h2, h3, h4, h5⟩
          refine ⟨h1, h2, h3, h4, ?_⟩
          intro i hi
          have hi' : i < (order ++ [u]).length := by simp; omega
          rcases h5 i hi' with ⟨hres, heq⟩
          exact ⟨hres, by simpa [List.getElem_append_left hi] using heq⟩

theorem bfsLoop_avoiding_fuel_irrel {g : Graph} {root : Nat}
    (hwf : g.WellFormed) (avoid : Nat → Bool)
    (havoid_closed : ∀ u v, g.Edge u v → avoid u = true → avoid v = true) :
    ∀ (f₁ f₂ : Nat) (vis : Nat → Bool) (queue order : List Nat),
      BfsAvoidInv g root avoid vis queue order →
      g.nodeBound - order.length ≤ f₁ →
      g.nodeBound - order.length ≤ f₂ →
      bfsLoop g f₁ vis queue order = bfsLoop g f₂ vis queue order := by
  intro f₁
  induction f₁ with
  | zero =>
      intro f₂ vis queue order hinv hf1 _
      have hqueue_nil : queue = [] := by
        cases queue with
        | nil => rfl
        | cons q rest =>
            have hlt : ∀ x ∈ order ++ q :: rest, x < g.nodeBound := by
              intro x hx
              have hr := hinv.reach_mem x (by simpa [List.mem_append] using hx)
              exact hwf.1 x hr.live_right
            have hle := nodup_length_le_bound (order ++ q :: rest) g.nodeBound hinv.nodup hlt
            simp only [List.length_append, List.length_cons] at hle
            omega
      subst hqueue_nil
      cases f₂ <;> simp [bfsLoop]
  | succ f₁ ih =>
      intro f₂ vis queue order hinv hf1 hf2
      cases queue with
      | nil =>
          cases f₂ <;> simp [bfsLoop]
      | cons u qtail =>
          cases f₂ with
          | zero =>
              have hlt : ∀ x ∈ order ++ u :: qtail, x < g.nodeBound := by
                intro x hx
                have hr := hinv.reach_mem x (by simpa [List.mem_append] using hx)
                exact hwf.1 x hr.live_right
              have hle := nodup_length_le_bound (order ++ u :: qtail) g.nodeBound hinv.nodup hlt
              simp only [List.length_append, List.length_cons] at hle
              omega
          | succ f₂ =>
              simp only [bfsLoop]
              have henq := enqueueNeighbors_avoiding_spec g (g.neighbors u) avoid vis []
                (fun _ h => by simp at h) List.nodup_nil (fun _ h => by simp at h) hinv.avoid_sub
              rcases henq with ⟨henq_sub, henq_na, henq_nd, _, henq_iff1, henq_iff2, henq_av⟩
              let vis' := (enqueueNeighbors g (g.neighbors u) vis []).1
              let added := (enqueueNeighbors g (g.neighbors u) vis []).2
              have hu_live : g.live u = true :=
                (hinv.reach_mem u (Or.inr List.mem_cons_self)).live_right
              have hu_na : avoid u = false := hinv.queue_not_avoid u List.mem_cons_self
              have hu_reach : g.Reachable root u := hinv.reach_mem u (Or.inr List.mem_cons_self)
              have hadded_disj : ∀ x ∈ order ++ u :: qtail, x ∉ added := by
                intro x hx hx_add
                rcases henq_sub x hx_add with h | ⟨_, _, hxv⟩
                · simp at h
                · have hvis_x : vis x = true :=
                    (hinv.vis_iff x).mpr (Or.inr (by simpa [List.mem_append] using hx))
                  rw [hvis_x] at hxv
                  contradiction
              have hnodup' : ((order ++ [u]) ++ (qtail ++ added)).Nodup := by
                have h1 : (order ++ u :: qtail).Nodup := hinv.nodup
                have hord_nd : order.Nodup := (List.nodup_append.mp h1).1
                have huq_nd : (u :: qtail).Nodup := (List.nodup_append.mp h1).2.1
                have hq_nd : qtail.Nodup := (List.nodup_cons.mp huq_nd).2
                have hu_not_q : u ∉ qtail := (List.nodup_cons.mp huq_nd).1
                have hdisj_oq := (List.nodup_append.mp h1).2.2
                have hord_u_nd : (order ++ [u]).Nodup :=
                  List.nodup_append.mpr ⟨hord_nd, List.nodup_singleton u,
                    fun a ha b hb hab => by simp at hb; subst hb hab; exact hdisj_oq a ha a List.mem_cons_self rfl⟩
                have hq_add_nd : (qtail ++ added).Nodup :=
                  List.nodup_append.mpr ⟨hq_nd, henq_nd,
                    fun a ha b hb hab => by
                      subst hab
                      exact hadded_disj a (List.mem_append.mpr (Or.inr (List.mem_cons_of_mem u ha))) hb⟩
                refine List.nodup_append.mpr ⟨hord_u_nd, hq_add_nd, ?_⟩
                intro a ha b hb hab
                subst hab
                rcases List.mem_append.mp hb with hb_q | hb_add
                · rcases List.mem_append.mp ha with ha_o | ha_u
                  · exact hdisj_oq a ha_o a (List.mem_cons_of_mem u hb_q) rfl
                  · simp only [List.mem_singleton] at ha_u; subst ha_u; exact hu_not_q hb_q
                · exact hadded_disj a (by
                    rcases List.mem_append.mp ha with ha_o | ha_u
                    · exact List.mem_append.mpr (Or.inl ha_o)
                    · simp only [List.mem_singleton] at ha_u; subst ha_u
                      exact List.mem_append.mpr (Or.inr List.mem_cons_self)) hb_add
              have hinv' : BfsAvoidInv g root avoid vis' (qtail ++ added) (order ++ [u]) := by
                refine ⟨hnodup', ?_, henq_av, havoid_closed, ?_, ?_, ?_, ?_, ?_⟩
                · rcases hinv.root_mem with hr | hr
                  · exact Or.inl (List.mem_append.mpr (Or.inl hr))
                  · rcases List.mem_cons.mp hr with rfl | hr_q
                    · exact Or.inl (List.mem_append.mpr (Or.inr List.mem_cons_self))
                    · exact Or.inr (List.mem_append.mpr (Or.inl hr_q))
                · intro x
                  rw [henq_iff1 x, hinv.vis_iff x]
                  simp only [List.mem_append, List.mem_cons, List.not_mem_nil,
                    not_false_eq_true, and_true]
                  tauto
                · intro x hx
                  rcases List.mem_append.mp hx with hx_o | hx_u
                  · exact hinv.order_not_avoid x hx_o
                  · simp only [List.mem_singleton] at hx_u; subst hx_u; exact hu_na
                · intro x hx
                  rcases List.mem_append.mp hx with hx_q | hx_add
                  · exact hinv.queue_not_avoid x (List.mem_cons_of_mem u hx_q)
                  · exact henq_na x hx_add
                · intro x hx
                  rcases hx with hx_ou | hx_qa
                  · rcases List.mem_append.mp hx_ou with hx_o | hx_u
                    · exact hinv.reach_mem x (Or.inl hx_o)
                    · simp only [List.mem_singleton] at hx_u; subst hx_u; exact hu_reach
                  · rcases List.mem_append.mp hx_qa with hx_q | hx_add
                    · exact hinv.reach_mem x (Or.inr (List.mem_cons_of_mem u hx_q))
                    · rcases henq_sub x hx_add with h | ⟨hx_nbr, hx_live, _⟩
                      · simp at h
                      · exact Reachable.step hu_reach ⟨hu_live, hx_nbr, hx_live⟩
                · intro w hw v he
                  rcases List.mem_append.mp hw with hw_o | hw_u
                  · exact (henq_iff1 v).mpr (Or.inl (hinv.order_closed w hw_o v he))
                  · simp only [List.mem_singleton] at hw_u; subst hw_u
                    exact (henq_iff2 v).mpr (Or.inr ⟨he.2.1, he.2.2⟩)
              have hf1' : g.nodeBound - (order ++ [u]).length ≤ f₁ := by
                simp only [List.length_append, List.length_singleton]; omega
              have hf2' : g.nodeBound - (order ++ [u]).length ≤ f₂ := by
                simp only [List.length_append, List.length_singleton]; omega
              exact ih f₂ vis' (qtail ++ added) (order ++ [u]) hinv' hf1' hf2'

theorem bfsAvoidInv_init {g : Graph} {root : Nat} (avoid : Nat → Bool)
    (havoid_closed : ∀ u v, g.Edge u v → avoid u = true → avoid v = true)
    (hroot_live : g.live root = true) (hroot_na : avoid root = false) :
    BfsAvoidInv g root avoid (fun x => if x = root then true else avoid x) [root] [] where
  nodup := by simp
  root_mem := Or.inr List.mem_cons_self
  avoid_sub := by
    intro x hx
    split
    · rfl
    · exact hx
  avoid_closed := havoid_closed
  vis_iff := by
    intro x
    simp only [List.not_mem_nil, List.mem_singleton, false_or]
    split
    · rename_i hxr; subst hxr; simp
    · rename_i hxr; simp [hxr]
  order_not_avoid := by intro x hx; simp at hx
  queue_not_avoid := by
    intro x hx
    simp only [List.mem_singleton] at hx
    subst hx
    exact hroot_na
  reach_mem := by
    intro x hx
    rcases hx with hx | hx
    · simp at hx
    · simp only [List.mem_singleton] at hx; subst hx; exact Reachable.refl hroot_live
  order_closed := by intro u hu; simp at hu

private structure SccCollectInv (g gRev : Graph) (processed : List Nat)
    (assigned : Nat → Bool) (acc : List (List Nat)) : Prop where
  nonempty : ∀ c ∈ acc, c ≠ []
  nodup : ∀ c ∈ acc, c.Nodup
  disjoint : acc.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂)
  scc_rep : ∀ c ∈ acc, ∃ r, g.live r = true ∧ ∀ v, v ∈ c ↔ g.Reachable r v ∧ g.Reachable v r
  topo : acc.Pairwise (fun c₁ c₂ => ∀ u ∈ c₁, ∀ v ∈ c₂, ¬ g.Reachable v u)
  assigned_iff : ∀ x, assigned x = true ↔ ∃ c ∈ acc, x ∈ c
  assigned_closed : ∀ u v, gRev.Edge u v → assigned u = true → assigned v = true
  processed_assigned : ∀ x ∈ processed, g.live x = true → assigned x = true

private theorem closed_of_reachableIn {g : Graph} {p : Nat → Bool}
    (hclosed : ∀ u v, g.Edge u v → p u = true → p v = true) :
    ∀ {k u v}, g.ReachableIn k u v → p u = true → p v = true := by
  intro k
  induction k with
  | zero =>
      intro u v hr hu
      cases hr with
      | zero _ => exact hu
  | succ k ih =>
      intro u v hr hu
      cases hr with
      | step hprev he => exact hclosed _ _ he (ih hprev hu)

private theorem sccCollectAux_spec {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ (rest processed : List Nat) (assigned : Nat → Bool) (acc : List (List Nat)),
      (sccFinishOrder g).reverse = processed ++ rest →
      SccCollectInv g gRev processed assigned acc →
      let res := sccCollectAux gRev rest assigned acc
      (∀ c ∈ res, c ≠ []) ∧
      (∀ c ∈ res, c.Nodup) ∧
      res.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) ∧
      (∀ c ∈ res, ∃ r, g.live r = true ∧ ∀ v, v ∈ c ↔ g.Reachable r v ∧ g.Reachable v r) ∧
      res.Pairwise (fun c₁ c₂ => ∀ u ∈ c₁, ∀ v ∈ c₂, ¬ g.Reachable v u) ∧
      (∀ x ∈ processed ++ rest, g.live x = true → ∃ c ∈ res, x ∈ c) := by
  intro rest
  induction rest with
  | nil =>
      intro processed assigned acc _ hinv
      simp only [sccCollectAux, List.append_nil]
      refine ⟨hinv.nonempty, hinv.nodup, hinv.disjoint, hinv.scc_rep, hinv.topo, ?_⟩
      intro x hx hxl
      exact (hinv.assigned_iff x).mp (hinv.processed_assigned x hx hxl)
  | cons root rem ih =>
      intro processed assigned acc hsplit hinv
      simp only [sccCollectAux]
      have hsplit' : (sccFinishOrder g).reverse = (processed ++ [root]) ++ rem := by
        simpa [List.append_assoc] using hsplit
      by_cases hcond : (gRev.live root && !assigned root) = true
      · simp only [hcond, ↓reduceIte]
        have hroot_liveRev : gRev.live root = true := by
          cases h1 : gRev.live root <;> cases h2 : assigned root <;> simp_all
        have hroot_live : g.live root = true := ht.2.1 root ▸ hroot_liveRev
        have hroot_na : assigned root = false := by
          cases h1 : gRev.live root <;> cases h2 : assigned root <;> simp_all
        let assigned0 : Nat → Bool := fun x => if x = root then true else assigned x
        let comp := bfsLoop gRev gRev.nodeBound assigned0 [root] []
        let assigned' : Nat → Bool := fun x => assigned x || comp.elem x
        have hbfs := bfsLoop_avoiding_spec hwfRev assigned hinv.assigned_closed
          gRev.nodeBound assigned0 [root] []
          (bfsAvoidInv_init assigned hinv.assigned_closed hroot_liveRev hroot_na)
          (Nat.le_refl _)
        rcases hbfs with ⟨hcomp_nd, hcomp_na, hcomp_reachRev, hcomp_complete, hcomp_pref⟩
        have hcomp_ne : comp ≠ [] := by
          have hmem : root ∈ comp := hcomp_complete root (Reachable.refl hroot_liveRev) hroot_na
          intro hnil
          rw [hnil] at hmem
          simp at hmem
        have hcomp_scc : ∀ v, v ∈ comp ↔ g.Reachable root v ∧ g.Reachable v root := by
          intro v
          constructor
          · intro hv
            have hrv_rev : gRev.Reachable root v := hcomp_reachRev v hv
            have hvr : g.Reachable v root := ht.reachable_iff.mp hrv_rev
            have hv_na : assigned v = false := hcomp_na v hv
            have hroot_not_proc : root ∉ processed := by
              intro hp
              have := hinv.processed_assigned root hp hroot_live
              rw [hroot_na] at this
              contradiction
            by_cases hrv : g.Reachable root v
            · exact ⟨hrv, hvr⟩
            · exfalso
              rcases sccFinishOrder_reverse_order hwf hsplit hvr hrv with
                ⟨u', hu'_proc, hvu', hu'v⟩
              have hu'_live : g.live u' = true := hvu'.live_right
              have hu'_ass : assigned u' = true := hinv.processed_assigned u' hu'_proc hu'_live
              rcases (hinv.assigned_iff u').mp hu'_ass with ⟨c, hc_acc, hu'_c⟩
              rcases hinv.scc_rep c hc_acc with ⟨r, _, hr_iff⟩
              have hru' : g.Reachable r u' := ((hr_iff u').mp hu'_c).1
              have hu'r : g.Reachable u' r := ((hr_iff u').mp hu'_c).2
              have hv_c : v ∈ c := (hr_iff v).mpr ⟨hru'.trans hu'v, hvu'.trans hu'r⟩
              have hv_ass : assigned v = true := (hinv.assigned_iff v).mpr ⟨c, hc_acc, hv_c⟩
              rw [hv_ass] at hv_na
              contradiction
          · rintro ⟨hrv, hvr⟩
            have hrv_rev : gRev.Reachable root v := ht.reachable_iff.mpr hvr
            by_cases hv_na : assigned v = false
            · exact hcomp_complete v hrv_rev hv_na
            · exfalso
              have hv_ass : assigned v = true := Bool.eq_true_of_not_eq_false hv_na
              rcases ht.reachable_iff.mpr hrv with ⟨k, hk⟩
              have hroot_ass : assigned root = true :=
                closed_of_reachableIn hinv.assigned_closed hk hv_ass
              rw [hroot_ass] at hroot_na
              contradiction
        have hcomp_disj : ∀ c ∈ acc, ∀ x, x ∈ c → x ∉ comp := by
          intro c hc x hxc hx_comp
          have hx_ass : assigned x = true := (hinv.assigned_iff x).mpr ⟨c, hc, hxc⟩
          have hx_na : assigned x = false := hcomp_na x hx_comp
          rw [hx_ass] at hx_na
          contradiction
        have hcomp_topo : ∀ c ∈ acc, ∀ u ∈ c, ∀ v ∈ comp, ¬ g.Reachable v u := by
          intro c hc u huc v hvc hvu
          have hv_scc := (hcomp_scc v).mp hvc
          have hroot_u : g.Reachable root u := hv_scc.1.trans hvu
          rcases (ht.reachable_iff.mpr hroot_u) with ⟨k, hk⟩
          have hu_ass : assigned u = true := (hinv.assigned_iff u).mpr ⟨c, hc, huc⟩
          have hroot_ass : assigned root = true :=
            closed_of_reachableIn hinv.assigned_closed hk hu_ass
          rw [hroot_ass] at hroot_na
          contradiction
        have hassigned'_closed : ∀ u v, gRev.Edge u v → assigned' u = true → assigned' v = true := by
          intro u v he hu
          simp only [assigned', Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq] at hu ⊢
          rcases hu with hu_a | hu_c
          · exact Or.inl (hinv.assigned_closed u v he hu_a)
          · by_cases hv_a : assigned v = true
            · exact Or.inl hv_a
            · have hv_na : assigned v = false := Bool.eq_false_iff.mpr hv_a
              have hu_scc := (hcomp_scc u).mp hu_c
              have hv_reachRev : gRev.Reachable root v :=
                Reachable.step (ht.reachable_iff.mpr hu_scc.2) he
              exact Or.inr (hcomp_complete v hv_reachRev hv_na)
        have hinv' : SccCollectInv g gRev (processed ++ [root]) assigned' (acc ++ [comp]) := by
          refine ⟨?_, ?_, ?_, ?_, ?_, ?_, hassigned'_closed, ?_⟩
          · intro c hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hinv.nonempty c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact hcomp_ne
          · intro c hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hinv.nodup c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact hcomp_nd
          · refine List.pairwise_append.mpr ⟨hinv.disjoint, List.pairwise_singleton _ _, ?_⟩
            intro c hc c' hc'
            simp only [List.mem_singleton] at hc'; subst hc'
            exact hcomp_disj c hc
          · intro c hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hinv.scc_rep c h1
            · simp only [List.mem_singleton] at h2; subst h2
              exact ⟨root, hroot_live, hcomp_scc⟩
          · refine List.pairwise_append.mpr ⟨hinv.topo, List.pairwise_singleton _ _, ?_⟩
            intro c hc c' hc'
            simp only [List.mem_singleton] at hc'; subst hc'
            exact hcomp_topo c hc
          · intro x
            simp only [assigned', Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq]
            constructor
            · rintro (h | h)
              · rcases (hinv.assigned_iff x).mp h with ⟨c, hc, hxc⟩
                exact ⟨c, List.mem_append.mpr (Or.inl hc), hxc⟩
              · exact ⟨comp, List.mem_append.mpr (Or.inr List.mem_cons_self), h⟩
            · rintro ⟨c, hc, hxc⟩
              rcases List.mem_append.mp hc with h1 | h2
              · exact Or.inl ((hinv.assigned_iff x).mpr ⟨c, h1, hxc⟩)
              · simp only [List.mem_singleton] at h2; subst h2; exact Or.inr hxc
          · intro x hx hxl
            simp only [assigned', Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq]
            rcases List.mem_append.mp hx with h1 | h2
            · exact Or.inl (hinv.processed_assigned x h1 hxl)
            · simp only [List.mem_singleton] at h2; subst h2
              exact Or.inr ((hcomp_scc x).mpr ⟨Reachable.refl hxl, Reachable.refl hxl⟩)
        rcases ih (processed ++ [root]) assigned' (acc ++ [comp]) hsplit' hinv' with
          ⟨h1, h2, h3, h4, h5, h6⟩
        refine ⟨h1, h2, h3, h4, h5, ?_⟩
        intro x hx hxl
        apply h6 x _ hxl
        simpa [List.append_assoc] using hx
      · have hcond_f : (gRev.live root && !assigned root) = false := by
          cases h : (gRev.live root && !assigned root) <;> simp_all
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        have hinv' : SccCollectInv g gRev (processed ++ [root]) assigned acc := by
          refine ⟨hinv.nonempty, hinv.nodup, hinv.disjoint, hinv.scc_rep, hinv.topo,
            hinv.assigned_iff, hinv.assigned_closed, ?_⟩
          · intro x hx hxl
            rcases List.mem_append.mp hx with h1 | h2
            · exact hinv.processed_assigned x h1 hxl
            · simp only [List.mem_singleton] at h2; subst h2
              have hxlRev : gRev.live x = true := (ht.2.1 x).symm ▸ hxl
              cases hax : assigned x
              · exfalso; simp [hxlRev, hax] at hcond_f
              · rfl
        rcases ih (processed ++ [root]) assigned acc hsplit' hinv' with
          ⟨h1, h2, h3, h4, h5, h6⟩
        refine ⟨h1, h2, h3, h4, h5, ?_⟩
        intro x hx hxl
        apply h6 x _ hxl
        simpa [List.append_assoc] using hx

private theorem sccCollectInv_init {g gRev : Graph} :
    SccCollectInv g gRev [] (fun _ => false) [] where
  nonempty := fun _ h => by simp at h
  nodup := fun _ h => by simp at h
  disjoint := List.Pairwise.nil
  scc_rep := fun _ h => by simp at h
  topo := List.Pairwise.nil
  assigned_iff := fun _ => by simp
  assigned_closed := fun _ _ _ h => by simp at h
  processed_assigned := fun _ h => by simp at h

/-! ### Wait: in `sccCollectAux_spec`, `prefix_kosaraju` needs `processed ++ [root]` in the `cons` case?
Wait: `sccCollectInv_init` has `processed = []`, where `r ∉ []`! Wait: for `processed ≠ []`, `r ∉ processed` does NOT imply `l₁ = processed` unless we know `r = rest.head`!
Let's check: in `sccCollectAux_spec`, we actually only invoke `hinv.prefix_kosaraju` on `r = root` (the head of `rest`)!
Look: `processed ++ root :: rem = (sccFinishOrder g).reverse`! So `l₁ = processed`, `r = root`, `l₂ = rem`!
Let's replace `prefix_kosaraju` in `SccCollectInv` with the exact fact:
`prefix_kosaraju` isn't even needed in `SccCollectInv`! Because `hsplit : (sccFinishOrder g).reverse = processed ++ root :: rem` DIRECTLY gives `sccFinishOrder_reverse_order hwf hsplit hur hru : ∃ u' ∈ processed, ...`!
Let's simplify `SccCollectInv` by removing `prefix_kosaraju` completely! That's even cleaner! -/

/-! ### Main Strongly Connected Components Theorems -/

/-- Every component returned by `stronglyConnectedComponents` is non-empty. -/
theorem stronglyConnectedComponents_nonempty {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ c ∈ stronglyConnectedComponents g gRev, c ≠ [] :=
  (sccCollectAux_spec hwf hwfRev ht (sccFinishOrder g).reverse [] (fun _ => false) []
    rfl sccCollectInv_init).1

/-- Every component returned by `stronglyConnectedComponents` has no duplicate nodes. -/
theorem stronglyConnectedComponents_nodup {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ c ∈ stronglyConnectedComponents g gRev, c.Nodup :=
  (sccCollectAux_spec hwf hwfRev ht (sccFinishOrder g).reverse [] (fun _ => false) []
    rfl sccCollectInv_init).2.1

/-- Distinct components returned by `stronglyConnectedComponents` are pairwise disjoint. -/
theorem stronglyConnectedComponents_disjoint {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    (stronglyConnectedComponents g gRev).Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) :=
  (sccCollectAux_spec hwf hwfRev ht (sccFinishOrder g).reverse [] (fun _ => false) []
    rfl sccCollectInv_init).2.2.1

/--
`stronglyConnectedComponents g gRev` covers every live node and contains only live nodes.
-/
theorem stronglyConnectedComponents_cover {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ u, g.live u = true ↔ ∃ c ∈ stronglyConnectedComponents g gRev, u ∈ c := by
  have hspec := sccCollectAux_spec hwf hwfRev ht (sccFinishOrder g).reverse [] (fun _ => false) []
    rfl sccCollectInv_init
  rcases hspec with ⟨_, _, _, hrep, _, hcov⟩
  intro u
  constructor
  · intro hu
    have hmem : u ∈ (sccFinishOrder g).reverse :=
      List.mem_reverse.mpr ((sccFinishOrder_mem_iff_live hwf u).mpr hu)
    exact hcov u hmem hu
  · rintro ⟨c, hc, huc⟩
    rcases hrep c hc with ⟨r, _, hr_iff⟩
    exact ((hr_iff u).mp huc).1.live_right

/--
Two nodes belong to the same component of `stronglyConnectedComponents g gRev` if and only if
they are mutually reachable in `g`.
-/
theorem stronglyConnectedComponents_same_iff_mutually_reachable {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ c ∈ stronglyConnectedComponents g gRev, ∀ u ∈ c, ∀ v,
      v ∈ c ↔ g.Reachable u v ∧ g.Reachable v u := by
  have hspec := sccCollectAux_spec hwf hwfRev ht (sccFinishOrder g).reverse [] (fun _ => false) []
    rfl sccCollectInv_init
  have hrep := hspec.2.2.2.1
  intro c hc u huc v
  rcases hrep c hc with ⟨r, _, hr_iff⟩
  have hru : g.Reachable r u := ((hr_iff u).mp huc).1
  have hur : g.Reachable u r := ((hr_iff u).mp huc).2
  constructor
  · intro hvc
    have hrv : g.Reachable r v := ((hr_iff v).mp hvc).1
    have hvr : g.Reachable v r := ((hr_iff v).mp hvc).2
    exact ⟨hur.trans hrv, hvr.trans hru⟩
  · rintro ⟨huv, hvu⟩
    exact (hr_iff v).mpr ⟨hru.trans huv, hvu.trans hur⟩

/--
Components returned by `stronglyConnectedComponents g gRev` are in topological order:
if `c₁` precedes `c₂`, no node in `c₂` can reach any node in `c₁`.
-/
theorem stronglyConnectedComponents_topological {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    (stronglyConnectedComponents g gRev).Pairwise
      (fun c₁ c₂ => ∀ u ∈ c₁, ∀ v ∈ c₂, ¬ g.Reachable v u) :=
  (sccCollectAux_spec hwf hwfRev ht (sccFinishOrder g).reverse [] (fun _ => false) []
    rfl sccCollectInv_init).2.2.2.2.1

/-- CSR corollary: every component returned by `stronglyConnectedComponentsCsr` is non-empty. -/
theorem stronglyConnectedComponentsCsr_nonempty {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph) :
    ∀ comp ∈ stronglyConnectedComponentsCsr c cRev, comp ≠ [] :=
  stronglyConnectedComponents_nonempty (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht

/-- CSR corollary: every component returned by `stronglyConnectedComponentsCsr` has no duplicates. -/
theorem stronglyConnectedComponentsCsr_nodup {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph) :
    ∀ comp ∈ stronglyConnectedComponentsCsr c cRev, comp.Nodup :=
  stronglyConnectedComponents_nodup (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht

/-- CSR corollary: distinct components returned by `stronglyConnectedComponentsCsr` are disjoint. -/
theorem stronglyConnectedComponentsCsr_disjoint {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph) :
    (stronglyConnectedComponentsCsr c cRev).Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) :=
  stronglyConnectedComponents_disjoint (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht

/-- CSR corollary: `stronglyConnectedComponentsCsr` covers every live node. -/
theorem stronglyConnectedComponentsCsr_cover {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph) :
    ∀ u, c.toGraph.live u = true ↔ ∃ comp ∈ stronglyConnectedComponentsCsr c cRev, u ∈ comp :=
  stronglyConnectedComponents_cover (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht

/-- CSR corollary: two nodes share a component iff they are mutually reachable. -/
theorem stronglyConnectedComponentsCsr_same_iff_mutually_reachable {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph) :
    ∀ comp ∈ stronglyConnectedComponentsCsr c cRev, ∀ u ∈ comp, ∀ v,
      v ∈ comp ↔ c.toGraph.Reachable u v ∧ c.toGraph.Reachable v u :=
  stronglyConnectedComponents_same_iff_mutually_reachable (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht

/-- CSR corollary: components are returned in topological order. -/
theorem stronglyConnectedComponentsCsr_topological {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph) :
    (stronglyConnectedComponentsCsr c cRev).Pairwise
      (fun c₁ c₂ => ∀ u ∈ c₁, ∀ v ∈ c₂, ¬ c.toGraph.Reachable v u) :=
  stronglyConnectedComponents_topological (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht

end GraphinaVerification

end
