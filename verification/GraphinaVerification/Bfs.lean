module

public import GraphinaVerification.Graph

@[expose] public section

namespace GraphinaVerification

open Graph

/--
Scan `nbrs` left-to-right, marking unvisited live neighbors as visited and
appending them to `added`.
-/
def enqueueNeighbors (g : Graph) :
    List Nat → (Nat → Bool) → List Nat → (Nat → Bool) × List Nat
  | [], visited, added => (visited, added)
  | v :: rest, visited, added =>
      if g.live v && !visited v then
        let visited' := fun x => if x = v then true else visited x
        enqueueNeighbors g rest visited' (added ++ [v])
      else
        enqueueNeighbors g rest visited added

/--
Fuel-bounded FIFO BFS loop. Under `g.WellFormed`, `fuel = g.nodeBound - order.length`
suffices to drain `queue` completely.
-/
def bfsLoop (g : Graph) :
    Nat → (Nat → Bool) → List Nat → List Nat → List Nat
  | 0, _, _, order => order
  | _ + 1, _, [], order => order
  | fuel + 1, visited, u :: qtail, order =>
      let (visited', added) := enqueueNeighbors g (g.neighbors u) visited []
      bfsLoop g fuel visited' (qtail ++ added) (order ++ [u])

/-- Executable BFS on `Graph`, matching Graphina's visitation order. -/
def bfs (g : Graph) (start : Nat) : List Nat :=
  if g.live start then
    let visited := fun x => x == start
    bfsLoop g g.nodeBound visited [start] []
  else
    []

/-- Executable BFS on a `CsrGraph`. -/
def bfsCsr (c : CsrGraph) (start : Nat) : List Nat :=
  bfs c.toGraph start

/-! ### Helper lemmas for `ReachableIn` and `MinDist` -/

theorem Reachable.minDist_exists {g : Graph} {u v : Nat} (h : g.Reachable u v) :
    ∃ d, g.MinDist u v d := by
  classical
  rcases h with ⟨k, hk⟩
  let P : Nat → Prop := fun n => g.ReachableIn n u v
  have hex : ∃ n, P n := ⟨k, hk⟩
  refine ⟨Nat.find hex, Nat.find_spec hex, ?_⟩
  intro m hm
  exact Nat.find_min hex hm

theorem Graph.ReachableIn.prefix_minDist {g : Graph} {k u v : Nat}
    (h : g.ReachableIn k u v) :
    ∀ d, g.MinDist u v d → d ≤ k := by
  intro d hd
  by_contra hlt
  have hlt' : k < d := Nat.lt_of_not_ge hlt
  exact hd.2 k hlt' h

theorem Graph.ReachableIn.exists_pred_of_succ {g : Graph} {k u v : Nat}
    (h : g.ReachableIn (k + 1) u v) :
    ∃ w, g.ReachableIn k u w ∧ g.Edge w v := by
  cases h with
  | step hprev he => exact ⟨_, hprev, he⟩

/-! ### Helper lemmas for `List` distinctness and bounded length -/

private theorem nodup_count_range_aux :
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

/-! ### Invariants for `enqueueNeighbors` -/

private theorem enqueueNeighbors_spec (g : Graph) (nbrs : List Nat)
    (visited : Nat → Bool) (added : List Nat)
    (hadded_live : ∀ x ∈ added, g.live x = true)
    (hadded_vis : ∀ x ∈ added, visited x = true)
    (hadded_nodup : added.Nodup) :
    let res := enqueueNeighbors g nbrs visited added
    (∀ x, res.1 x = true ↔ visited x = true ∨ (x ∈ res.2 ∧ x ∉ added)) ∧
    (∀ x ∈ res.2, x ∈ added ∨ (x ∈ nbrs ∧ g.live x = true ∧ visited x = false)) ∧
    (∀ x ∈ added, x ∈ res.2) ∧
    (∀ x ∈ res.2, res.1 x = true) ∧
    (∀ x ∈ res.2, g.live x = true) ∧
    res.2.Nodup := by
  induction nbrs generalizing visited added with
  | nil =>
      refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
      · intro x; simp [enqueueNeighbors]
      · intro x hx; exact Or.inl hx
      · intro x hx; exact hx
      · intro x hx; exact hadded_vis x hx
      · intro x hx; exact hadded_live x hx
      · exact hadded_nodup
  | cons v rest ih =>
      simp only [enqueueNeighbors]
      by_cases hcond : (g.live v && !visited v) = true
      · simp only [hcond, ↓reduceIte]
        have hv : g.live v = true ∧ visited v = false := by
          cases h1 : g.live v <;> cases h2 : visited v <;> simp_all
        have hv_not_vis : visited v = false := hv.2
        have hv_not_added : v ∉ added := by
          intro hmem
          have := hadded_vis v hmem
          rw [hv_not_vis] at this
          contradiction
        let visited' : Nat → Bool := fun x => if x = v then true else visited x
        let added' : List Nat := added ++ [v]
        have hadded'_live : ∀ x ∈ added', g.live x = true := by
          intro x hx
          rcases List.mem_append.mp hx with h₁ | h₂
          · exact hadded_live x h₁
          · simp at h₂; subst h₂; exact hv.1
        have hadded'_vis : ∀ x ∈ added', visited' x = true := by
          intro x hx
          rcases List.mem_append.mp hx with h₁ | h₂
          · simp only [visited']
            split
            · rfl
            · exact hadded_vis x h₁
          · simp at h₂; subst h₂; simp [visited']
        have hadded'_nodup : added'.Nodup := by
          refine List.nodup_append.mpr ⟨hadded_nodup, List.nodup_singleton v, ?_⟩
          intro x hx y hy hxy
          simp at hy
          subst hy hxy
          exact hv_not_added hx
        have hrec := ih visited' added' hadded'_live hadded'_vis hadded'_nodup
        rcases hrec with ⟨hvis, hmem, hsub, hres_vis, hres_live, hres_nodup⟩
        refine ⟨?_, ?_, ?_, hres_vis, hres_live, hres_nodup⟩
        · intro x
          rw [hvis x]
          constructor
          · rintro (h | ⟨hx, hnot⟩)
            · simp only [visited'] at h
              split at h
              · rename_i heq
                subst heq
                exact Or.inr ⟨hsub x (by simp [added']), hv_not_added⟩
              · exact Or.inl h
            · refine Or.inr ⟨hx, ?_⟩
              intro hxa
              exact hnot (List.mem_append.mpr (Or.inl hxa))
          · rintro (h | ⟨hx, hnot⟩)
            · left
              simp only [visited']
              split
              · rfl
              · exact h
            · by_cases hxv : x = v
              · subst hxv
                left
                simp [visited']
              · right
                refine ⟨hx, ?_⟩
                intro hxa
                rcases List.mem_append.mp hxa with h₁ | h₂
                · exact hnot h₁
                · simp at h₂; exact hxv h₂
        · intro x hx
          rcases hmem x hx with h₁ | ⟨hr, hl, hvis'⟩
          · rcases List.mem_append.mp h₁ with ha | hb
            · exact Or.inl ha
            · simp at hb; subst hb
              exact Or.inr ⟨List.mem_cons_self, hv.1, hv_not_vis⟩
          · refine Or.inr ⟨List.mem_cons_of_mem v hr, hl, ?_⟩
            simp only [visited'] at hvis'
            split at hvis'
            · contradiction
            · exact hvis'
        · intro x hx
          exact hsub x (List.mem_append.mpr (Or.inl hx))
      · have hcond_f : (g.live v && !visited v) = false := by
          cases h : (g.live v && !visited v) <;> simp_all
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        have hrec := ih visited added hadded_live hadded_vis hadded_nodup
        rcases hrec with ⟨hvis, hmem, hsub, hres_vis, hres_live, hres_nodup⟩
        refine ⟨hvis, ?_, hsub, hres_vis, hres_live, hres_nodup⟩
        intro x hx
        rcases hmem x hx with ha | ⟨hr, hl, hvis'⟩
        · exact Or.inl ha
        · exact Or.inr ⟨List.mem_cons_of_mem v hr, hl, hvis'⟩

private theorem enqueueNeighbors_complete (g : Graph) (nbrs : List Nat)
    (visited : Nat → Bool) (added : List Nat) :
    ∀ v ∈ nbrs, g.live v = true → (enqueueNeighbors g nbrs visited added).1 v = true := by
  induction nbrs generalizing visited added with
  | nil =>
      intro v hv
      simp at hv
  | cons u rest ih =>
      intro v hv hlive
      simp only [enqueueNeighbors]
      rcases List.mem_cons.mp hv with rfl | hrest
      · by_cases hcond : (g.live v && !visited v) = true
        · simp only [hcond, ↓reduceIte]
          have hmono : ∀ (l : List Nat) (vis : Nat → Bool) (add : List Nat),
              vis v = true → (enqueueNeighbors g l vis add).1 v = true := by
            intro l vis add hvis
            induction l generalizing vis add with
            | nil => exact hvis
            | cons a r ih_l =>
                simp only [enqueueNeighbors]
                split
                · apply ih_l
                  split <;> simp_all
                · exact ih_l vis add hvis
          apply hmono
          simp
        · have hcond_f : (g.live v && !visited v) = false := by
            cases h : (g.live v && !visited v) <;> simp_all
          simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
          have hvis_true : visited v = true := by
            cases h2 : visited v <;> simp_all
          have hmono : ∀ (l : List Nat) (vis : Nat → Bool) (add : List Nat),
              vis v = true → (enqueueNeighbors g l vis add).1 v = true := by
            intro l vis add hvis
            induction l generalizing vis add with
            | nil => exact hvis
            | cons a r ih_l =>
                simp only [enqueueNeighbors]
                split
                · apply ih_l
                  split <;> simp_all
                · exact ih_l vis add hvis
          exact hmono rest visited added hvis_true
      · split
        · exact ih _ _ v hrest hlive
        · exact ih _ _ v hrest hlive

/-! ### Full `bfsLoop` invariant -/

private structure BfsStateInv (g : Graph) (start : Nat)
    (visited : Nat → Bool) (queue order : List Nat) : Prop where
  nodup : (order ++ queue).Nodup
  vis_iff : ∀ x, visited x = true ↔ x ∈ order ∨ x ∈ queue
  live_of_vis : ∀ x, visited x = true → g.live x = true
  start_vis : visited start = true
  reach_of_vis : ∀ x, visited x = true → g.Reachable start x
  order_closed : ∀ u ∈ order, ∀ v, g.Edge u v → visited v = true
  dist_mono : ∀ i j (hi : i < (order ++ queue).length) (hj : j < (order ++ queue).length),
    i ≤ j → ∀ di dj, g.MinDist start ((order ++ queue)[i]) di →
      g.MinDist start ((order ++ queue)[j]) dj → di ≤ dj
  queue_bound : ∀ u qtail, queue = u :: qtail →
    ∀ x ∈ order ++ queue, ∀ du dx, g.MinDist start u du → g.MinDist start x dx → dx ≤ du + 1

private theorem bfsStateInv_length_le {g : Graph} {start : Nat}
    {visited : Nat → Bool} {queue order : List Nat}
    (hwf : g.WellFormed) (hinv : BfsStateInv g start visited queue order) :
    order.length + queue.length ≤ g.nodeBound := by
  have hlt : ∀ x ∈ order ++ queue, x < g.nodeBound := by
    intro x hx
    have hvis : visited x = true := by
      rw [hinv.vis_iff]
      exact List.mem_append.mp hx
    exact hwf.1 x (hinv.live_of_vis x hvis)
  have hlen := nodup_count_range_aux (order ++ queue) g.nodeBound hinv.nodup hlt
  simpa [List.length_append] using hlen

private theorem minDist_newly_discovered {g : Graph} {start u v : Nat}
    {visited : Nat → Bool} {queue order qtail : List Nat}
    (hinv : BfsStateInv g start visited queue order)
    (hq : queue = u :: qtail)
    (hedge : g.Edge u v)
    (hnot_vis : visited v = false)
    {du dv : Nat} (hdu : g.MinDist start u du) (hdv : g.MinDist start v dv) :
    dv = du + 1 := by
  have hle : dv ≤ du + 1 := by
    have hreach : g.ReachableIn (du + 1) start v := ReachableIn.step hdu.1 hedge
    exact hreach.prefix_minDist dv hdv
  have hge : du + 1 ≤ dv := by
    by_contra hlt
    have hdv_le : dv ≤ du := by omega
    have hcontra : ∀ k, k ≤ du → ∀ x, g.ReachableIn k start x → visited x = false → False := by
      intro k
      induction k with
      | zero =>
          intro _ x hrx hnv
          cases hrx with
          | zero _ =>
              rw [hinv.start_vis] at hnv
              contradiction
      | succ k ih =>
          intro hk_le x hrx hnv
          rcases hrx.exists_pred_of_succ with ⟨w, hrw, hewx⟩
          by_cases hvw : visited w = true
          · have hw_mem : w ∈ order ∨ w ∈ queue := (hinv.vis_iff w).mp hvw
            rcases hw_mem with hw_ord | hw_q
            · have := hinv.order_closed w hw_ord x hewx
              rw [this] at hnv
              contradiction
            · rcases List.mem_iff_getElem.mp hw_q with ⟨j, hj, rfl⟩
              have hu_idx : order.length < (order ++ queue).length := by
                simp [hq]
              have hw_idx : order.length + j < (order ++ queue).length := by
                simp; omega
              have hle_idx : order.length ≤ order.length + j := Nat.le_add_right _ _
              have hu_eq : (order ++ queue)[order.length]'hu_idx = u := by
                simp [hq]
              have hw_eq : (order ++ queue)[order.length + j]'hw_idx = queue[j]'hj := by
                simp
              rcases (Reachable.minDist_exists ⟨k, hrw⟩) with ⟨dw, hdw⟩
              have hdu_le_dw : du ≤ dw := by
                have := hinv.dist_mono order.length (order.length + j) hu_idx hw_idx hle_idx du dw
                rw [hu_eq, hw_eq] at this
                exact this hdu hdw
              have hdw_le_k : dw ≤ k := hrw.prefix_minDist dw hdw
              omega
          · have hvw_false : visited w = false := by
              cases h : visited w <;> simp_all
            exact ih (by omega) w hrw hvw_false
    exact hcontra dv hdv_le v hdv.1 hnot_vis
  omega

private theorem bfsStateInv_step {g : Graph} {start u : Nat}
    {visited : Nat → Bool} {qtail order : List Nat}
    (_hwf : g.WellFormed)
    (hinv : BfsStateInv g start visited (u :: qtail) order) :
    let res := enqueueNeighbors g (g.neighbors u) visited []
    BfsStateInv g start res.1 (qtail ++ res.2) (order ++ [u]) := by
  have henq := enqueueNeighbors_spec g (g.neighbors u) visited []
    (fun _ hx => by simp at hx)
    (fun _ hx => by simp at hx)
    List.nodup_nil
  rcases henq with ⟨hvis_iff, hmem_res, _, hres_vis, hres_live, hres_nodup⟩
  set res := enqueueNeighbors g (g.neighbors u) visited []
  have hdisj_added : ∀ x ∈ res.2, x ∉ order ++ (u :: qtail) := by
    intro x hx hmem
    rcases hmem_res x hx with hnil | ⟨_, _, hvis_f⟩
    · simp at hnil
    · have hvis_t : visited x = true := by
        rw [hinv.vis_iff]
        exact List.mem_append.mp hmem
      rw [hvis_t] at hvis_f
      contradiction
  have hlist_eq : (order ++ [u]) ++ (qtail ++ res.2) = (order ++ (u :: qtail)) ++ res.2 := by
    simp [List.append_assoc]
  have hnodup' : ((order ++ [u]) ++ (qtail ++ res.2)).Nodup := by
    rw [hlist_eq]
    refine List.nodup_append.mpr ⟨hinv.nodup, hres_nodup, ?_⟩
    intro x hx₁ y hx₂ hxy
    subst hxy
    exact hdisj_added x hx₂ hx₁
  have hvis_iff' : ∀ x, res.1 x = true ↔ x ∈ order ++ [u] ∨ x ∈ qtail ++ res.2 := by
    intro x
    rw [hvis_iff x, hinv.vis_iff x]
    simp only [List.mem_append, List.mem_cons, List.not_mem_nil,
      not_false_eq_true, and_true]
    tauto
  have hlive_of_vis' : ∀ x, res.1 x = true → g.live x = true := by
    intro x hx
    rcases (hvis_iff x).mp hx with h | ⟨hmem, _⟩
    · exact hinv.live_of_vis x h
    · exact hres_live x hmem
  have hstart_vis' : res.1 start = true :=
    (hvis_iff start).mpr (Or.inl hinv.start_vis)
  have hu_vis : visited u = true := (hinv.vis_iff u).mpr (Or.inr List.mem_cons_self)
  have hu_live : g.live u = true := hinv.live_of_vis u hu_vis
  have hu_reach : g.Reachable start u := hinv.reach_of_vis u hu_vis
  have hreach_of_vis' : ∀ x, res.1 x = true → g.Reachable start x := by
    intro x hx
    rcases (hvis_iff x).mp hx with h | ⟨hmem, _⟩
    · exact hinv.reach_of_vis x h
    · rcases hmem_res x hmem with hnil | ⟨hnbr, hxl, _⟩
      · simp at hnil
      · exact Reachable.step hu_reach ⟨hu_live, hnbr, hxl⟩
  have horder_closed' : ∀ w ∈ order ++ [u], ∀ v, g.Edge w v → res.1 v = true := by
    intro w hw v he
    rcases List.mem_append.mp hw with hw_ord | hw_u
    · exact (hvis_iff v).mpr (Or.inl (hinv.order_closed w hw_ord v he))
    · simp at hw_u
      subst hw_u
      exact enqueueNeighbors_complete g (g.neighbors w) visited [] v he.2.1 he.2.2
  rcases Reachable.minDist_exists hu_reach with ⟨du, hdu⟩
  have hadded_dist : ∀ x ∈ res.2, g.MinDist start x (du + 1) := by
    intro x hx
    rcases hmem_res x hx with hnil | ⟨hnbr, hxl, hnv⟩
    · simp at hnil
    · have hedge : g.Edge u x := ⟨hu_live, hnbr, hxl⟩
      rcases Reachable.minDist_exists (Reachable.step hu_reach hedge) with ⟨dx, hdx⟩
      have hdx_eq := minDist_newly_discovered hinv rfl hedge hnv hdu hdx
      simpa [hdx_eq] using hdx
  have hdist_mono' : ∀ i j (hi : i < ((order ++ [u]) ++ (qtail ++ res.2)).length)
      (hj : j < ((order ++ [u]) ++ (qtail ++ res.2)).length), i ≤ j →
      ∀ di dj, g.MinDist start (((order ++ [u]) ++ (qtail ++ res.2))[i]) di →
      g.MinDist start (((order ++ [u]) ++ (qtail ++ res.2))[j]) dj → di ≤ dj := by
    intro i j hi hj hij di dj hdi hdj
    let L₁ := order ++ (u :: qtail)
    have hi' : i < (L₁ ++ res.2).length := by simpa [L₁, hlist_eq] using hi
    have hj' : j < (L₁ ++ res.2).length := by simpa [L₁, hlist_eq] using hj
    have hdi' : g.MinDist start ((L₁ ++ res.2)[i]'hi') di := by
      simpa [L₁, hlist_eq] using hdi
    have hdj' : g.MinDist start ((L₁ ++ res.2)[j]'hj') dj := by
      simpa [L₁, hlist_eq] using hdj
    by_cases hi1 : i < L₁.length
    · by_cases hj1 : j < L₁.length
      · have h1 := hinv.dist_mono i j hi1 hj1 hij di dj
        simpa [List.getElem_append_left hi1, List.getElem_append_left hj1, L₁] using h1
          (by simpa [List.getElem_append_left hi1] using hdi')
          (by simpa [List.getElem_append_left hj1] using hdj')
      · have hj2 : j - L₁.length < res.2.length := by
          simp only [List.length_append] at hj'; omega
        have hx_mem : (L₁ ++ res.2)[i]'hi' ∈ L₁ := by
          rw [List.getElem_append_left hi1]
          exact List.getElem_mem hi1
        have hy_mem : (L₁ ++ res.2)[j]'hj' ∈ res.2 := by
          rw [List.getElem_append_right (by omega)]
          exact List.getElem_mem hj2
        have hdi_le : di ≤ du + 1 := hinv.queue_bound u qtail rfl _ hx_mem du di hdu hdi'
        have hdj_eq : dj = du + 1 := MinDist.unique hdj' (hadded_dist _ hy_mem)
        omega
    · have hj1 : ¬ j < L₁.length := by omega
      have hi2 : i - L₁.length < res.2.length := by
        simp only [List.length_append] at hi'; omega
      have hj2 : j - L₁.length < res.2.length := by
        simp only [List.length_append] at hj'; omega
      have hx_mem : (L₁ ++ res.2)[i]'hi' ∈ res.2 := by
        rw [List.getElem_append_right (by omega)]
        exact List.getElem_mem hi2
      have hy_mem : (L₁ ++ res.2)[j]'hj' ∈ res.2 := by
        rw [List.getElem_append_right (by omega)]
        exact List.getElem_mem hj2
      have hdi_eq : di = du + 1 := MinDist.unique hdi' (hadded_dist _ hx_mem)
      have hdj_eq : dj = du + 1 := MinDist.unique hdj' (hadded_dist _ hy_mem)
      omega
  have hqueue_bound' : ∀ u' qtail', qtail ++ res.2 = u' :: qtail' →
      ∀ x ∈ (order ++ [u]) ++ (qtail ++ res.2),
      ∀ du' dx, g.MinDist start u' du' → g.MinDist start x dx → dx ≤ du' + 1 := by
    intro u' qtail' hq' x hx du' dx hdu' hdx
    have hdu_le_du' : du ≤ du' := by
      have hu'_mem : u' ∈ qtail ++ res.2 := by rw [hq']; exact List.mem_cons_self
      rcases List.mem_append.mp hu'_mem with hu'_qt | hu'_res
      · rcases List.mem_iff_getElem.mp hu'_qt with ⟨j, hj, rfl⟩
        have hu_idx : order.length < (order ++ (u :: qtail)).length := by simp
        have hu'_idx : order.length + (j + 1) < (order ++ (u :: qtail)).length := by
          simp; omega
        have h1 := hinv.dist_mono order.length (order.length + (j + 1)) hu_idx hu'_idx
          (by omega) du du'
        simp only [List.getElem_append_right (Nat.le_refl _), Nat.sub_self,
          List.getElem_cons_zero] at h1
        have h2 : (order ++ (u :: qtail))[order.length + (j + 1)]'hu'_idx = qtail[j]'hj := by
          simp
        rw [h2] at h1
        exact h1 hdu hdu'
      · have heq := MinDist.unique hdu' (hadded_dist u' hu'_res)
        omega
    rw [hlist_eq] at hx
    rcases List.mem_append.mp hx with hx1 | hx2
    · have hle := hinv.queue_bound u qtail rfl x hx1 du dx hdu hdx
      omega
    · have heq := MinDist.unique hdx (hadded_dist x hx2)
      omega
  exact ⟨hnodup', hvis_iff', hlive_of_vis', hstart_vis', hreach_of_vis',
    horder_closed', hdist_mono', hqueue_bound'⟩

private theorem bfsLoop_spec {g : Graph} {start : Nat} (hwf : g.WellFormed) :
    ∀ (fuel : Nat) (visited : Nat → Bool) (queue order : List Nat),
    BfsStateInv g start visited queue order →
    g.nodeBound ≤ order.length + fuel →
    let res := bfsLoop g fuel visited queue order
    (order.length ≤ res.length) ∧
    (∀ i (hi : i < order.length), ∃ (hres : i < res.length), res[i]'hres = order[i]) ∧
    (∀ x, visited x = true → x ∈ res) ∧
    (∀ x ∈ res, g.Reachable start x) ∧
    res.Nodup ∧
    (∀ u ∈ res, ∀ v, g.Edge u v → v ∈ res) ∧
    (∀ i j (hi : i < res.length) (hj : j < res.length), i ≤ j →
      ∀ di dj, g.MinDist start (res[i]) di → g.MinDist start (res[j]) dj → di ≤ dj) := by
  intro fuel
  induction fuel with
  | zero =>
      intro visited queue order hinv hfuel
      have hlen := bfsStateInv_length_le hwf hinv
      have hq_nil : queue = [] := by
        cases queue with
        | nil => rfl
        | cons _ _ => simp only [List.length_cons] at hlen; omega
      subst hq_nil
      simp only [bfsLoop]
      refine ⟨Nat.le_refl _, ?_, ?_, ?_, ?_, ?_, ?_⟩
      · intro i hi; exact ⟨hi, trivial⟩
      · intro x hx
        have := (hinv.vis_iff x).mp hx
        simpa using this
      · intro x hx
        exact hinv.reach_of_vis x ((hinv.vis_iff x).mpr (Or.inl hx))
      · simpa using hinv.nodup
      · intro u hu v he
        have hv := hinv.order_closed u hu v he
        have := (hinv.vis_iff v).mp hv
        simpa using this
      · simpa using hinv.dist_mono
  | succ fuel ih =>
      intro visited queue order hinv hfuel
      cases queue with
      | nil =>
          simp only [bfsLoop]
          refine ⟨Nat.le_refl _, ?_, ?_, ?_, ?_, ?_, ?_⟩
          · intro i hi; exact ⟨hi, trivial⟩
          · intro x hx
            have := (hinv.vis_iff x).mp hx
            simpa using this
          · intro x hx
            exact hinv.reach_of_vis x ((hinv.vis_iff x).mpr (Or.inl hx))
          · simpa using hinv.nodup
          · intro u hu v he
            have hv := hinv.order_closed u hu v he
            have := (hinv.vis_iff v).mp hv
            simpa using this
          · simpa using hinv.dist_mono
      | cons u qtail =>
          simp only [bfsLoop]
          have hinv' := bfsStateInv_step hwf hinv
          have hfuel' : g.nodeBound ≤ (order ++ [u]).length + fuel := by
            simp only [List.length_append, List.length_singleton]
            omega
          have hrec := ih _ _ (order ++ [u]) hinv' hfuel'
          rcases hrec with ⟨hlen, hpref, hvis_sub, hreach, hnodup, hclosed, hdist⟩
          have hlen_ord : order.length ≤ (bfsLoop g fuel
              (enqueueNeighbors g (g.neighbors u) visited []).1
              (qtail ++ (enqueueNeighbors g (g.neighbors u) visited []).2)
              (order ++ [u])).length := by
            simp only [List.length_append, List.length_singleton] at hlen
            omega
          refine ⟨hlen_ord, ?_, ?_, hreach, hnodup, hclosed, hdist⟩
          · intro i hi
            have hi' : i < (order ++ [u]).length := by
              simp only [List.length_append, List.length_singleton]; omega
            rcases hpref i hi' with ⟨hres, heq⟩
            refine ⟨hres, ?_⟩
            simpa [List.getElem_append_left hi] using heq
          · intro x hx
            apply hvis_sub x
            have hx_mem : x ∈ order ++ (u :: qtail) := List.mem_append.mpr ((hinv.vis_iff x).mp hx)
            have hx_mem' : x ∈ (order ++ [u]) ++ (qtail ++ (enqueueNeighbors g (g.neighbors u) visited []).2) := by
              simp only [List.append_assoc, List.mem_append, List.mem_cons] at hx_mem ⊢
              tauto
            exact (hinv'.vis_iff x).mpr (List.mem_append.mp hx_mem')

private theorem bfsStateInv_init {g : Graph} {start : Nat} (hstart : g.live start = true) :
    BfsStateInv g start (fun x => x == start) [start] [] where
  nodup := by simp
  vis_iff := by intro x; simp [beq_iff_eq]
  live_of_vis := by
    intro x hx
    simp only [beq_iff_eq] at hx
    subst hx
    exact hstart
  start_vis := by simp
  reach_of_vis := by
    intro x hx
    simp only [beq_iff_eq] at hx
    subst hx
    exact Reachable.refl hstart
  order_closed := by intro u hu; simp at hu
  dist_mono := by
    intro i j hi hj hij di dj hdi hdj
    simp only [List.nil_append, List.length_singleton] at hi hj
    have hi0 : i = 0 := by omega
    have hj0 : j = 0 := by omega
    subst hi0 hj0
    have heq := MinDist.unique hdi hdj
    omega
  queue_bound := by
    intro u qtail hq x hx du dx hdu hdx
    simp only [List.cons.injEq] at hq
    rcases hq with ⟨rfl, rfl⟩
    simp only [List.nil_append, List.mem_singleton] at hx
    subst hx
    have heq := MinDist.unique hdu hdx
    omega

/-! ### Main BFS Theorems -/

/-- A missing or removed start node produces an empty traversal list. -/
theorem bfs_missing_start {g : Graph} {start : Nat} (h : g.live start = false) :
    bfs g start = [] := by
  simp [bfs, h]

/-- A live start node is the first element of `bfs g start`. -/
theorem bfs_head {g : Graph} {start : Nat} (hwf : g.WellFormed) (hstart : g.live start = true) :
    (bfs g start).head? = some start := by
  simp only [bfs, hstart, ↓reduceIte]
  have hinv := bfsStateInv_init hstart
  cases hnb : g.nodeBound with
  | zero =>
      have := hwf.1 start hstart
      omega
  | succ nb =>
      simp only [bfsLoop]
      have hinv' := bfsStateInv_step hwf hinv
      have hrec := bfsLoop_spec hwf nb _ _ [start] hinv' (by simp [hnb])
      rcases hrec with ⟨_, hpref, _, _, _, _, _⟩
      rcases hpref 0 (by simp) with ⟨hres_len, h0⟩
      cases hres : bfsLoop g nb
          (enqueueNeighbors g (g.neighbors start) (fun x => x == start) []).1
          ((enqueueNeighbors g (g.neighbors start) (fun x => x == start) []).2)
          [start] with
      | nil =>
          simp only [List.nil_append] at hres_len
          rw [hres] at hres_len
          simp at hres_len
      | cons a rest =>
          simp only [List.nil_append, hres, List.getElem_cons_zero] at h0
          simp only [List.nil_append]
          rw [hres, h0]
          rfl

/-- Every node returned by `bfs` is live. -/
theorem bfs_live {g : Graph} {start : Nat} (hwf : g.WellFormed) :
    ∀ v ∈ bfs g start, g.live v = true := by
  intro v hv
  by_cases hstart : g.live start = true
  · simp only [bfs, hstart, ↓reduceIte] at hv
    have hrec := bfsLoop_spec hwf g.nodeBound _ [start] [] (bfsStateInv_init hstart) (by simp)
    exact (hrec.2.2.2.1 v hv).live_right
  · have hf : g.live start = false := by
      cases h : g.live start <;> simp_all
    rw [bfs_missing_start hf] at hv
    simp at hv

/-- `bfs` never visits any node more than once (even with self-loops, parallel edges, or cycles). -/
theorem bfs_nodup {g : Graph} {start : Nat} (hwf : g.WellFormed) :
    (bfs g start).Nodup := by
  by_cases hstart : g.live start = true
  · simp only [bfs, hstart, ↓reduceIte]
    have hrec := bfsLoop_spec hwf g.nodeBound _ [start] [] (bfsStateInv_init hstart) (by simp)
    exact hrec.2.2.2.2.1
  · have hf : g.live start = false := by
      cases h : g.live start <;> simp_all
    rw [bfs_missing_start hf]
    exact List.nodup_nil

private theorem bfs_closed_reachable {g : Graph} {res : List Nat}
    (hclosed : ∀ u ∈ res, ∀ v, g.Edge u v → v ∈ res)
    {k u v : Nat} (hk : g.ReachableIn k u v) (hu : u ∈ res) : v ∈ res := by
  induction hk with
  | zero _ => exact hu
  | step _ he ih => exact hclosed _ (ih hu) _ he

/-- `bfs g start` contains exactly the nodes reachable from `start`. -/
theorem bfs_mem_iff_reachable {g : Graph} {start : Nat}
    (hwf : g.WellFormed) (hstart : g.live start = true) :
    ∀ v, v ∈ bfs g start ↔ g.Reachable start v := by
  simp only [bfs, hstart, ↓reduceIte]
  have hrec := bfsLoop_spec hwf g.nodeBound _ [start] [] (bfsStateInv_init hstart) (by simp)
  rcases hrec with ⟨_, _, hvis_sub, hreach, _, hclosed, _⟩
  intro v
  constructor
  · intro hv
    exact hreach v hv
  · rintro ⟨k, hk⟩
    exact bfs_closed_reachable hclosed hk (hvis_sub start (by simp))

/-- `bfs g start` visits nodes in non-decreasing unweighted shortest-path distance from `start`. -/
theorem bfs_distance_monotone {g : Graph} {start : Nat}
    (hwf : g.WellFormed) (hstart : g.live start = true) :
    ∀ i j (hi : i < (bfs g start).length) (hj : j < (bfs g start).length),
      i ≤ j → ∀ di dj,
        g.MinDist start ((bfs g start)[i]) di →
        g.MinDist start ((bfs g start)[j]) dj → di ≤ dj := by
  simp only [bfs, hstart, ↓reduceIte]
  have hrec := bfsLoop_spec hwf g.nodeBound _ [start] [] (bfsStateInv_init hstart) (by simp)
  exact hrec.2.2.2.2.2.2

/-- `bfsCsr` contains exactly the nodes reachable from `start` in `c.toGraph`. -/
theorem bfsCsr_mem_iff_reachable {c : CsrGraph} {start : Nat}
    (hc : c.WellFormed) (hstart : c.toGraph.live start = true) :
    ∀ v, v ∈ bfsCsr c start ↔ c.toGraph.Reachable start v :=
  bfs_mem_iff_reachable (CsrGraph.toGraph_wellFormed hc) hstart

/-- `bfsCsr` never returns duplicate node indices. -/
theorem bfsCsr_nodup {c : CsrGraph} {start : Nat} (hc : c.WellFormed) :
    (bfsCsr c start).Nodup :=
  bfs_nodup (CsrGraph.toGraph_wellFormed hc)

end GraphinaVerification

end
