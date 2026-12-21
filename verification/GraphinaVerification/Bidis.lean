module

public import GraphinaVerification.Graph

@[expose] public section

namespace GraphinaVerification

open Graph

/--
Scan `nbrs` of node `u` during one level of bidirectional BFS.
Marks newly discovered live neighbors in `vis`, records `parent[v] := u`, appends them to `acc`,
and stops immediately if a neighbor is already in `otherVis`.
-/
def bidisScanNeighbors (g : Graph) :
    List Nat → (Nat → Bool) → (Nat → Bool) → (Nat → Nat) → Nat → List Nat → Option Nat →
      (Nat → Bool) × (Nat → Nat) × List Nat × Option Nat
  | _, vis, _, parent, _, acc, some m => (vis, parent, acc, some m)
  | [], vis, _, parent, _, acc, none => (vis, parent, acc, none)
  | v :: rest, vis, otherVis, parent, u, acc, none =>
      if g.live v && !vis v then
        let vis' := fun x => if x = v then true else vis x
        let parent' := fun x => if x = v then u else parent x
        let acc' := acc ++ [v]
        if otherVis v then
          (vis', parent', acc', some v)
        else
          bidisScanNeighbors g rest vis' otherVis parent' u acc' none
      else
        bidisScanNeighbors g rest vis otherVis parent u acc none

/--
Expand one full BFS frontier `frontier` in `g`, stopping as soon as `otherVis` is reached.
-/
def bidisExpandLevel (g : Graph) :
    List Nat → (Nat → Bool) → (Nat → Bool) → (Nat → Nat) → List Nat → Option Nat →
      (Nat → Bool) × (Nat → Nat) × List Nat × Option Nat
  | _, vis, _, parent, next, some m => (vis, parent, next, some m)
  | [], vis, _, parent, next, none => (vis, parent, next, none)
  | u :: rest, vis, otherVis, parent, next, none =>
      let r := bidisScanNeighbors g (g.neighbors u) vis otherVis parent u next none
      bidisExpandLevel g rest r.1 otherVis r.2.1 r.2.2.1 r.2.2.2

/--
Fuel-bounded level-synchronous bidirectional BFS loop over `(g, gRev)`.
Alternates expanding the forward frontier in `g` and the backward frontier in `gRev`.
-/
def bidisLoop (g gRev : Graph) :
    Nat → (Nat → Bool) → (Nat → Bool) → (Nat → Nat) → (Nat → Nat) →
      List Nat → List Nat → Option (Nat × (Nat → Nat) × (Nat → Nat))
  | 0, _, _, _, _, _, _ => none
  | fuel + 1, fwdVis, bwdVis, fwdPar, bwdPar, fwdFront, bwdFront =>
      if fwdFront.isEmpty || bwdFront.isEmpty then
        none
      else
        let fwdRes := bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none
        match fwdRes.2.2.2 with
        | some meet => some (meet, fwdRes.2.1, bwdPar)
        | none =>
            let bwdRes := bidisExpandLevel gRev bwdFront bwdVis fwdRes.1 bwdPar [] none
            match bwdRes.2.2.2 with
            | some meet => some (meet, fwdRes.2.1, bwdRes.2.1)
            | none =>
                bidisLoop g gRev fuel fwdRes.1 bwdRes.1 fwdRes.2.1 bwdRes.2.1
                  fwdRes.2.2.1 bwdRes.2.2.1

/-- Follow `parent` pointers from `cur` while `cur < bound`, appending to `acc`. -/
def followParent (parent : Nat → Nat) (bound : Nat) : Nat → Nat → List Nat → List Nat
  | 0, _, acc => acc
  | fuel + 1, cur, acc =>
      if cur < bound then
        followParent parent bound fuel (parent cur) (acc ++ [cur])
      else
        acc

/--
Executable bidirectional unweighted shortest-path search on `(g, gRev)`,
matching Graphina's `bidis_csr` kernel.
-/
def bidis (g gRev : Graph) (start target : Nat) : Option (List Nat) :=
  if !g.live start || !g.live target then
    none
  else if start = target then
    some [start]
  else
    let fwdVis := fun x => x == start
    let bwdVis := fun x => x == target
    let initPar := fun _ : Nat => g.nodeBound
    match bidisLoop g gRev g.nodeBound fwdVis bwdVis initPar initPar [start] [target] with
    | none => none
    | some (meet, fwdPar, bwdPar) =>
        let revPrefix := followParent fwdPar g.nodeBound g.nodeBound meet []
        let prefixPath := revPrefix.reverse
        some (followParent bwdPar g.nodeBound (g.nodeBound - prefixPath.length) (bwdPar meet) prefixPath)

/-- Executable bidirectional shortest-path search on a CSR graph and its transpose CSR graph. -/
def bidisCsr (c cRev : CsrGraph) (start target : Nat) : Option (List Nat) :=
  bidis c.toGraph cRev.toGraph start target

/-! ### Helper Lemmas for Distance, Counting, and `followParent` -/

private theorem minDist_pred {g : Graph} {u v d : Nat}
    (h : g.MinDist u v (d + 1)) :
    ∃ w, g.MinDist u w d ∧ g.Edge w v := by
  rcases h.1 with hreach
  cases hreach with
  | step hprev he =>
      rename_i w
      refine ⟨w, ⟨hprev, fun d' hd' hr' => ?_⟩, he⟩
      have hlt : d' + 1 < d + 1 := Nat.succ_lt_succ hd'
      exact h.2 (d' + 1) hlt (ReachableIn.step hr' he)

private theorem minDist_exists_all_levels {g : Graph} {u v d : Nat}
    (h : g.MinDist u v d) :
    ∀ k ≤ d, ∃ w, g.MinDist u w k := by
  induction d generalizing v with
  | zero =>
      intro k hk
      have hk0 : k = 0 := by omega
      subst hk0
      exact ⟨v, h⟩
  | succ d ih =>
      intro k hk
      by_cases hkeq : k = d + 1
      · subst hkeq; exact ⟨v, h⟩
      · rcases minDist_pred h with ⟨w, hw, _⟩
        exact ih hw k (by omega)

private theorem countP_disjoint_le (n : Nat) (p q : Nat → Bool)
    (hdisj : ∀ x, ¬ (p x = true ∧ q x = true)) :
    (List.range n).countP p + (List.range n).countP q ≤ n := by
  have hgen : ∀ (l : List Nat), l.countP p + l.countP q ≤ l.length := by
    intro l
    induction l with
    | nil => simp
    | cons a rest ih =>
        simp only [List.countP_cons, List.length_cons]
        cases hp : p a <;> cases hq : q a
        · simp; omega
        · simp; omega
        · simp; omega
        · exact False.elim (hdisj a ⟨hp, hq⟩)
  simpa using hgen (List.range n)

private theorem countP_ge_of_witnesses (l : List Nat) (p : Nat → Bool)
    (k : Nat) (f : Nat → Nat)
    (hmem : ∀ i < k, f i ∈ l)
    (hp : ∀ i < k, p (f i) = true)
    (hinj : ∀ i j, i < k → j < k → f i = f j → i = j) :
    k ≤ l.countP p := by
  induction k generalizing l with
  | zero => simp
  | succ k ih =>
      have hk_mem : f k ∈ l := hmem k (Nat.lt_succ_self k)
      have hk_p : p (f k) = true := hp k (Nat.lt_succ_self k)
      have hcount_erase : l.countP p = (l.erase (f k)).countP p + 1 := by
        clear ih hmem hp hinj
        induction l with
        | nil => simp at hk_mem
        | cons a rest ih_l =>
            simp only [List.mem_cons] at hk_mem
            rcases hk_mem with rfl | hrest
            · simp [List.erase_cons_head, hk_p]
            · by_cases ha : a = f k
              · subst ha
                simp [List.erase_cons_head, hk_p]
              · have hne : ¬ (a == f k) = true := by simp [ha]
                rw [List.erase_cons_tail hne]
                simp only [List.countP_cons]
                have := ih_l hrest
                omega
      rw [hcount_erase]
      have hle := ih (l.erase (f k))
        (fun i hi => by
          have hne : f i ≠ f k := fun heq => by
            have := hinj i k (Nat.lt_succ_of_lt hi) (Nat.lt_succ_self k) heq
            omega
          exact (List.mem_erase_of_ne hne).mpr (hmem i (Nat.lt_succ_of_lt hi)))
        (fun i hi => hp i (Nat.lt_succ_of_lt hi))
        (fun i j hi hj heq => hinj i j (Nat.lt_succ_of_lt hi) (Nat.lt_succ_of_lt hj) heq)
      omega

private theorem followParent_spec {g : Graph} (hwf : g.WellFormed)
    (origin : Nat) (parent : Nat → Nat) (vis : Nat → Bool)
    (horigin_live : g.live origin = true)
    (hpar_orig : parent origin = g.nodeBound)
    (_hvis_orig : vis origin = true)
    (hpar_edge : ∀ x, vis x = true → x ≠ origin →
      vis (parent x) = true ∧ g.Edge (parent x) x)
    (hpar_dist : ∀ x d, vis x = true → g.MinDist origin x d → d > 0 →
      g.MinDist origin (parent x) (d - 1)) :
    ∀ (k d x : Nat) (acc : List Nat),
      vis x = true → g.MinDist origin x d → d < k →
      let res := followParent parent g.nodeBound k x acc
      ∃ tail, res = acc ++ tail ∧
        tail.length = d + 1 ∧
        tail.head? = some x ∧
        tail.getLast? = some origin ∧
        g.ValidPath tail.reverse := by
  intro k
  induction k with
  | zero =>
      intro _ _ _ _ _ hd
      omega
  | succ k ih =>
      intro d x acc hx_vis hx_dist hd_lt
      simp only [followParent]
      have hx_live : g.live x = true := hx_dist.1.live_right
      have hx_bnd : x < g.nodeBound := hwf.1 x hx_live
      simp only [hx_bnd, ↓reduceIte]
      by_cases hxo : x = origin
      · rw [hxo] at hx_dist
        have hd0 : d = 0 := by
          by_cases h0 : d = 0
          · exact h0
          · exact absurd (ReachableIn.zero horigin_live) (fun h => hx_dist.2 0 (Nat.pos_of_ne_zero h0) h)
        subst hd0
        rw [hxo, hpar_orig]
        have hdone : followParent parent g.nodeBound k g.nodeBound (acc ++ [origin]) =
            acc ++ [origin] := by
          cases k with
          | zero => rfl
          | succ k' => simp [followParent]
        rw [hdone]
        refine ⟨[origin], by simp, rfl, by simp, by simp, ?_⟩
        simpa [ValidPath] using horigin_live
      · have hd_pos : 0 < d := by
          by_cases h0 : d = 0
          · subst h0
            cases hx_dist.1 with
            | zero _ => exact absurd rfl hxo
          · exact Nat.pos_of_ne_zero h0
        have hp_vis := (hpar_edge x hx_vis hxo).1
        have hp_edge := (hpar_edge x hx_vis hxo).2
        have hp_dist := hpar_dist x d hx_vis hx_dist hd_pos
        have hrec := ih (d - 1) (parent x) (acc ++ [x]) hp_vis hp_dist (by omega)
        rcases hrec with ⟨tail, hres, hlen, hhead, hlast, hvp⟩
        refine ⟨x :: tail, by simpa [List.append_assoc] using hres, ?_, rfl, ?_, ?_⟩
        · simp [hlen]; omega
        · cases htail : tail with
          | nil => rw [htail] at hlen; simp at hlen
          | cons b rest =>
              rw [htail] at hlast
              simpa [List.getLast?_cons_cons] using hlast
        · have hlast_rev : tail.reverse.getLast? = some (parent x) := by
            cases htail : tail with
            | nil => rw [htail] at hlen; simp at hlen
            | cons b rest =>
                rw [htail] at hhead
                simp only [List.head?_cons, Option.some.injEq] at hhead
                subst hhead
                simp [List.getLast?_reverse]
          have hsingle : g.ValidPath [parent x, x] := ⟨hp_edge, hp_edge.2.2⟩
          have hglue := ValidPath.append_at hvp hsingle hlast_rev rfl
          simpa [List.reverse_cons] using hglue

private theorem followParent_bwd_spec {g gRev : Graph}
    (_hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev)
    (target : Nat) (bPar : Nat → Nat) (bVis : Nat → Bool)
    (htarg_live : g.live target = true)
    (hbpar_targ : bPar target = g.nodeBound)
    (hbvis_targ : bVis target = true)
    (hbpar_edge : ∀ x, bVis x = true → x ≠ target →
      bVis (bPar x) = true ∧ gRev.Edge (bPar x) x)
    (hbpar_dist : ∀ x d, bVis x = true → gRev.MinDist target x d → d > 0 →
      gRev.MinDist target (bPar x) (d - 1)) :
    ∀ (k db x : Nat) (prefixPath : List Nat),
      bVis x = true → gRev.MinDist target x db → db ≤ k →
      prefixPath ≠ [] → prefixPath.getLast? = some x → g.ValidPath prefixPath →
      let res := followParent bPar g.nodeBound k (bPar x) prefixPath
      g.ValidPath res ∧
        res.head? = prefixPath.head? ∧
        res.getLast? = some target ∧
        res.length = prefixPath.length + db := by
  intro k db x prefixPath hx_vis hx_dist hdb_le hne hlast hvp
  have htarg_rev : gRev.live target = true := (ht.2.1 target).symm ▸ htarg_live
  by_cases hxt : x = target
  · subst hxt
    have hdb0 : db = 0 := by
      by_cases h0 : db = 0
      · exact h0
      · exact absurd (ReachableIn.zero htarg_rev) (fun h => hx_dist.2 0 (Nat.pos_of_ne_zero h0) h)
    subst hdb0
    rw [hbpar_targ]
    have hdone : followParent bPar g.nodeBound k g.nodeBound prefixPath = prefixPath := by
      cases k with
      | zero => rfl
      | succ k' => simp [followParent]
    rw [hdone]
    exact ⟨hvp, rfl, hlast, by simp⟩
  · have hdb_pos : 0 < db := by
      by_cases h0 : db = 0
      · subst h0
        cases hx_dist.1 with
        | zero _ => exact absurd rfl hxt
      · exact Nat.pos_of_ne_zero h0
    have hp_vis := (hbpar_edge x hx_vis hxt).1
    have hp_edge_rev := (hbpar_edge x hx_vis hxt).2
    have hp_edge : g.Edge x (bPar x) := (ht.2.2 x (bPar x)).mp hp_edge_rev
    have hp_dist := hbpar_dist x db hx_vis hx_dist hdb_pos
    have hrec := followParent_spec hwfRev target bPar bVis htarg_rev
      (by simpa [ht.1] using hbpar_targ) hbvis_targ
      hbpar_edge hbpar_dist k (db - 1) (bPar x) prefixPath hp_vis hp_dist (by omega)
    rcases hrec with ⟨tail, hres, hlen, hhead, hlast_tail, hvp_rev⟩
    have hvp_tail : g.ValidPath tail := by
      simpa using ValidPath.reverse_of_transpose ht hvp_rev
    have hvp_ext : g.ValidPath (x :: tail) := by
      cases htail : tail with
      | nil => rw [htail] at hlen; simp at hlen
      | cons b rest =>
          rw [htail] at hhead hvp_tail
          simp only [List.head?_cons, Option.some.injEq] at hhead
          subst hhead
          exact ⟨hp_edge, hvp_tail⟩
    have hglue := ValidPath.append_at hvp hvp_ext hlast rfl
    have hres' : followParent bPar g.nodeBound k (bPar x) prefixPath = prefixPath ++ tail := by
      simpa [ht.1] using hres
    rw [hres']
    refine ⟨by simpa using hglue, ?_, ?_, ?_⟩
    · cases prefixPath with
      | nil => contradiction
      | cons a as => simp
    · cases htail : tail with
      | nil => rw [htail] at hlen; simp at hlen
      | cons b rest =>
          rw [htail] at hlast_tail
          simp [List.getLast?_append_of_ne_nil prefixPath (List.cons_ne_nil b rest), hlast_tail]
    · simp [hlen]; omega

/-! ### Level-Synchronous Bidirectional BFS Invariants -/

private structure SideInv (g : Graph) (origin : Nat) (depth : Nat)
    (vis : Nat → Bool) (par : Nat → Nat) (front : List Nat) : Prop where
  orig_live : g.live origin = true
  vis_iff : ∀ x, vis x = true ↔ ∃ d ≤ depth, g.ReachableIn d origin x
  front_iff : ∀ x, x ∈ front ↔ g.MinDist origin x depth
  par_orig : par origin = g.nodeBound
  par_edge : ∀ x, vis x = true → x ≠ origin → vis (par x) = true ∧ g.Edge (par x) x
  par_dist : ∀ x d, vis x = true → g.MinDist origin x d → d > 0 →
    g.MinDist origin (par x) (d - 1)

private structure ScanInv (g : Graph) (origin : Nat) (depth : Nat)
    (prevVis otherVis : Nat → Bool)
    (vis : Nat → Bool) (par : Nat → Nat) (next : List Nat) : Prop where
  vis_iff : ∀ x, vis x = true ↔ prevVis x = true ∨ x ∈ next
  next_min : ∀ x ∈ next, g.MinDist origin x (depth + 1)
  next_disj : ∀ x ∈ next, otherVis x = false
  par_orig : par origin = g.nodeBound
  par_edge : ∀ x, vis x = true → x ≠ origin → vis (par x) = true ∧ g.Edge (par x) x
  par_dist : ∀ x d, vis x = true → g.MinDist origin x d → d > 0 →
    g.MinDist origin (par x) (d - 1)

private theorem bidisScanNeighbors_vis_mono (g : Graph) :
    ∀ (nbrs : List Nat) (vis otherVis : Nat → Bool) (par : Nat → Nat)
      (u : Nat) (next : List Nat) (meet : Option Nat),
      ∀ x, vis x = true →
        (bidisScanNeighbors g nbrs vis otherVis par u next meet).1 x = true := by
  intro nbrs
  induction nbrs with
  | nil =>
      intro vis otherVis par u next meet x hx
      cases meet <;> simp [bidisScanNeighbors, hx]
  | cons v rest ih =>
      intro vis otherVis par u next meet x hx
      cases meet with
      | some m => simp [bidisScanNeighbors, hx]
      | none =>
          simp only [bidisScanNeighbors]
          split
          · split
            · simp [hx]
            · apply ih
              simp [hx]
          · exact ih vis otherVis par u next none x hx

private theorem bidisExpandLevel_vis_mono (g : Graph) :
    ∀ (front : List Nat) (vis otherVis : Nat → Bool) (par : Nat → Nat)
      (next : List Nat) (meet : Option Nat),
      ∀ x, vis x = true →
        (bidisExpandLevel g front vis otherVis par next meet).1 x = true := by
  intro front
  induction front with
  | nil =>
      intro vis otherVis par next meet x hx
      cases meet <;> simp [bidisExpandLevel, hx]
  | cons u rest ih =>
      intro vis otherVis par next meet x hx
      cases meet with
      | some m => simp [bidisExpandLevel, hx]
      | none =>
          simp only [bidisExpandLevel]
          apply ih
          exact bidisScanNeighbors_vis_mono g (g.neighbors u) vis otherVis par u next none x hx

private theorem scanNeighbors_spec {g : Graph} (_hwf : g.WellFormed)
    {origin depth : Nat} {prevVis otherVis : Nat → Bool}
    (hprev : ∀ x, prevVis x = true ↔ ∃ d ≤ depth, g.ReachableIn d origin x)
    (horig_live : g.live origin = true)
    (hdisj_prev : ∀ x, ¬ (prevVis x = true ∧ otherVis x = true)) :
    ∀ (nbrs : List Nat) (vis : Nat → Bool) (par : Nat → Nat) (u : Nat) (next : List Nat),
      ScanInv g origin depth prevVis otherVis vis par next →
      g.MinDist origin u depth →
      (∀ v ∈ nbrs, v ∈ g.neighbors u) →
      let r := bidisScanNeighbors g nbrs vis otherVis par u next none
      (r.2.2.2 = none →
        ScanInv g origin depth prevVis otherVis r.1 r.2.1 r.2.2.1 ∧
        (∀ v ∈ nbrs, g.live v = true → r.1 v = true ∧ otherVis v = false)) ∧
      (∀ m, r.2.2.2 = some m →
        g.MinDist origin m (depth + 1) ∧
        otherVis m = true ∧
        r.2.1 origin = g.nodeBound ∧
        (∀ x, r.1 x = true → x ≠ origin → r.1 (r.2.1 x) = true ∧ g.Edge (r.2.1 x) x) ∧
        (∀ x d, r.1 x = true → g.MinDist origin x d → d > 0 →
          g.MinDist origin (r.2.1 x) (d - 1)) ∧
        r.1 m = true) := by
  intro nbrs
  induction nbrs with
  | nil =>
      intro vis par u next hinv _ _
      simp only [bidisScanNeighbors]
      refine ⟨fun _ => ⟨hinv, fun _ hv => by simp at hv⟩, fun _ hm => by simp at hm⟩
  | cons v rest ih =>
      intro vis par u next hinv hu_dist hnbrs
      simp only [bidisScanNeighbors]
      have hv_nbr : v ∈ g.neighbors u := hnbrs v List.mem_cons_self
      have hrest_nbr : ∀ w ∈ rest, w ∈ g.neighbors u :=
        fun w hw => hnbrs w (List.mem_cons_of_mem v hw)
      have hu_live : g.live u = true := hu_dist.1.live_right
      by_cases hcond : (g.live v && !vis v) = true
      · simp only [hcond, ↓reduceIte]
        have hv_live : g.live v = true := by
          cases h1 : g.live v <;> cases h2 : vis v <;> simp_all
        have hv_not_vis : vis v = false := by
          cases h1 : g.live v <;> cases h2 : vis v <;> simp_all
        have hv_not_prev : prevVis v = false := by
          by_cases hp : prevVis v = true
          · have hv_vis := (hinv.vis_iff v).mpr (Or.inl hp)
            rw [hv_not_vis] at hv_vis
            contradiction
          · exact Bool.eq_false_iff.mpr hp
        have hv_min : g.MinDist origin v (depth + 1) := by
          refine ⟨ReachableIn.step hu_dist.1 ⟨hu_live, hv_nbr, hv_live⟩, fun d' hd' hr' => ?_⟩
          have hv_prev : prevVis v = true := (hprev v).mpr ⟨d', by omega, hr'⟩
          rw [hv_not_prev] at hv_prev
          contradiction
        have hv_ne_orig : v ≠ origin := by
          intro heq
          have hv_prev : prevVis origin = true :=
            (hprev origin).mpr ⟨0, Nat.zero_le _, ReachableIn.zero horig_live⟩
          rw [← heq, hv_not_prev] at hv_prev
          contradiction
        have hu_vis : vis u = true :=
          (hinv.vis_iff u).mpr (Or.inl ((hprev u).mpr ⟨depth, le_rfl, hu_dist.1⟩))
        let vis' := fun x => if x = v then true else vis x
        let par' := fun x => if x = v then u else par x
        have hpar'_orig : par' origin = g.nodeBound := by
          simp [par', hv_ne_orig.symm, hinv.par_orig]
        have hpar'_edge : ∀ x, vis' x = true → x ≠ origin →
            vis' (par' x) = true ∧ g.Edge (par' x) x := by
          intro x hx hxo
          simp only [vis', par'] at hx ⊢
          by_cases hxv : x = v
          · subst hxv
            simp only [↓reduceIte]
            split
            · exact ⟨rfl, ⟨hu_live, hv_nbr, hv_live⟩⟩
            · exact ⟨hu_vis, ⟨hu_live, hv_nbr, hv_live⟩⟩
          · simp only [hxv, ↓reduceIte] at hx ⊢
            have hpe := hinv.par_edge x hx hxo
            split
            · exact ⟨rfl, hpe.2⟩
            · exact hpe
        have hpar'_dist : ∀ x d, vis' x = true → g.MinDist origin x d → d > 0 →
            g.MinDist origin (par' x) (d - 1) := by
          intro x d hx hd hd_pos
          simp only [vis'] at hx
          simp only [par']
          by_cases hxv : x = v
          · subst hxv
            simp only [↓reduceIte]
            have hdeq : d = depth + 1 := MinDist.unique hd hv_min
            subst hdeq
            simpa using hu_dist
          · simp [hxv] at hx ⊢
            exact hinv.par_dist x d hx hd hd_pos
        by_cases hother : otherVis v = true
        · simp only [hother, ↓reduceIte]
          refine ⟨fun hnone => by simp at hnone, fun m hm => ?_⟩
          simp only [Option.some.injEq] at hm
          subst hm
          exact ⟨hv_min, hother, hpar'_orig, hpar'_edge, hpar'_dist, by simp⟩
        · have hother_f : otherVis v = false := Bool.eq_false_iff.mpr hother
          simp only [hother_f, Bool.false_eq_true, ↓reduceIte]
          have hinv' : ScanInv g origin depth prevVis otherVis vis' par' (next ++ [v]) := by
            refine ⟨?_, ?_, ?_, hpar'_orig, hpar'_edge, hpar'_dist⟩
            · intro x
              simp only [vis', List.mem_append, List.mem_singleton]
              constructor
              · intro hx
                split at hx
                · rename_i heq; subst heq; exact Or.inr (Or.inr rfl)
                · rcases (hinv.vis_iff x).mp hx with h | h
                  · exact Or.inl h
                  · exact Or.inr (Or.inl h)
              · rintro (hp | (hn | rfl))
                · split
                  · rfl
                  · exact (hinv.vis_iff x).mpr (Or.inl hp)
                · split
                  · rfl
                  · exact (hinv.vis_iff x).mpr (Or.inr hn)
                · simp
            · intro x hx
              rcases List.mem_append.mp hx with hx | hxs
              · exact hinv.next_min x hx
              · simp only [List.mem_singleton] at hxs; subst hxs; exact hv_min
            · intro x hx
              rcases List.mem_append.mp hx with hx | hxs
              · exact hinv.next_disj x hx
              · simp only [List.mem_singleton] at hxs; subst hxs; exact hother_f
          have hrec := ih vis' par' u (next ++ [v]) hinv' hu_dist hrest_nbr
          dsimp only [vis', par'] at hrec ⊢
          refine ⟨fun hnone => ?_, fun m hm => ?_⟩
          · rcases hrec.1 hnone with ⟨hinv_res, hrest_ok⟩
            refine ⟨hinv_res, fun w hw hwl => ?_⟩
            rcases List.mem_cons.mp hw with hweq | hw_rest
            · rw [hweq]
              refine ⟨?_, hother_f⟩
              exact bidisScanNeighbors_vis_mono g rest (fun x => if x = v then true else vis x)
                otherVis (fun x => if x = v then u else par x) u (next ++ [v]) none v
                (by simp)
            · exact hrest_ok w hw_rest hwl
          · exact hrec.2 m hm
      · have hcond_f : (g.live v && !vis v) = false := by
          cases h1 : g.live v <;> cases h2 : vis v <;> simp_all
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        have hrec := ih vis par u next hinv hu_dist hrest_nbr
        refine ⟨fun hnone => ?_, fun m hm => ?_⟩
        · rcases hrec.1 hnone with ⟨hinv_res, hrest_ok⟩
          refine ⟨hinv_res, fun w hw hwl => ?_⟩
          rcases List.mem_cons.mp hw with rfl | hw_rest
          · have hv_vis : vis w = true := by
              cases h1 : vis w
              · simp [hwl, h1] at hcond_f
              · rfl
            have hw_not_other : otherVis w = false := by
              rcases (hinv.vis_iff w).mp hv_vis with hp | hn
              · by_cases ho : otherVis w = true
                · exact False.elim (hdisj_prev w ⟨hp, ho⟩)
                · exact Bool.eq_false_iff.mpr ho
              · exact hinv.next_disj w hn
            refine ⟨?_, hw_not_other⟩
            exact bidisScanNeighbors_vis_mono g rest vis otherVis par u next none w hv_vis
          · exact hrest_ok w hw_rest hwl
        · exact hrec.2 m hm

private theorem expandLevel_aux_spec {g : Graph} (hwf : g.WellFormed)
    {origin depth : Nat} {prevVis otherVis : Nat → Bool}
    (hprev : ∀ x, prevVis x = true ↔ ∃ d ≤ depth, g.ReachableIn d origin x)
    (horig_live : g.live origin = true)
    (hdisj_prev : ∀ x, ¬ (prevVis x = true ∧ otherVis x = true)) :
    ∀ (front : List Nat) (vis : Nat → Bool) (par : Nat → Nat) (next : List Nat),
      ScanInv g origin depth prevVis otherVis vis par next →
      (∀ u ∈ front, g.MinDist origin u depth) →
      let r := bidisExpandLevel g front vis otherVis par next none
      (r.2.2.2 = none →
        ScanInv g origin depth prevVis otherVis r.1 r.2.1 r.2.2.1 ∧
        (∀ u ∈ front, ∀ v ∈ g.neighbors u, g.live v = true → r.1 v = true ∧ otherVis v = false)) ∧
      (∀ m, r.2.2.2 = some m →
        g.MinDist origin m (depth + 1) ∧
        otherVis m = true ∧
        r.2.1 origin = g.nodeBound ∧
        (∀ x, r.1 x = true → x ≠ origin → r.1 (r.2.1 x) = true ∧ g.Edge (r.2.1 x) x) ∧
        (∀ x d, r.1 x = true → g.MinDist origin x d → d > 0 →
          g.MinDist origin (r.2.1 x) (d - 1)) ∧
        r.1 m = true) := by
  intro front
  induction front with
  | nil =>
      intro vis par next hinv _
      simp only [bidisExpandLevel]
      refine ⟨fun _ => ⟨hinv, fun _ hu => by simp at hu⟩, fun _ hm => by simp at hm⟩
  | cons u rest ih =>
      intro vis par next hinv hfront
      simp only [bidisExpandLevel]
      have hu_dist := hfront u List.mem_cons_self
      have hrest_dist : ∀ w ∈ rest, g.MinDist origin w depth :=
        fun w hw => hfront w (List.mem_cons_of_mem u hw)
      have hscan := scanNeighbors_spec hwf hprev horig_live hdisj_prev
        (g.neighbors u) vis par u next hinv hu_dist (fun _ h => h)
      cases hres : (bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).2.2.2 with
      | some m =>
          have hm := hscan.2 m hres
          have hdone : bidisExpandLevel g rest
              (bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).1 otherVis
              (bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).2.1
              (bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).2.2.1
              (some m) =
              ((bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).1,
               (bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).2.1,
               (bidisScanNeighbors g (g.neighbors u) vis otherVis par u next none).2.2.1,
               some m) := by
            cases rest <;> simp [bidisExpandLevel]
          rw [hdone]
          refine ⟨fun hnone => by simp at hnone, fun m' hm' => ?_⟩
          simp only [Option.some.injEq] at hm'
          subst hm'
          exact hm
      | none =>
          have hscan_ok := hscan.1 hres
          have hrec := ih _ _ _ hscan_ok.1 hrest_dist
          refine ⟨fun hnone => ?_, fun m hm => ?_⟩
          · rcases hrec.1 hnone with ⟨hinv_res, hrest_ok⟩
            refine ⟨hinv_res, fun w hw v hv hvl => ?_⟩
            rcases List.mem_cons.mp hw with rfl | hw_rest
            · have hvw := hscan_ok.2 v hv hvl
              refine ⟨?_, hvw.2⟩
              exact bidisExpandLevel_vis_mono g rest _ otherVis _ _ none v hvw.1
            · exact hrest_ok w hw_rest v hv hvl
          · exact hrec.2 m hm

private theorem expandLevel_spec {g : Graph} (hwf : g.WellFormed)
    {origin depth : Nat} {vis otherVis : Nat → Bool} {par : Nat → Nat} {front : List Nat}
    (hside : SideInv g origin depth vis par front)
    (hdisj : ∀ x, ¬ (vis x = true ∧ otherVis x = true)) :
    let r := bidisExpandLevel g front vis otherVis par [] none
    (r.2.2.2 = none →
      SideInv g origin (depth + 1) r.1 r.2.1 r.2.2.1 ∧
      (∀ x, ¬ (r.1 x = true ∧ otherVis x = true))) ∧
    (∀ m, r.2.2.2 = some m →
      g.MinDist origin m (depth + 1) ∧
      otherVis m = true ∧
      r.2.1 origin = g.nodeBound ∧
      (∀ x, r.1 x = true → x ≠ origin → r.1 (r.2.1 x) = true ∧ g.Edge (r.2.1 x) x) ∧
      (∀ x d, r.1 x = true → g.MinDist origin x d → d > 0 →
        g.MinDist origin (r.2.1 x) (d - 1)) ∧
      r.1 m = true) := by
  have hscan0 : ScanInv g origin depth vis otherVis vis par [] :=
    { vis_iff := fun x => by simp
      next_min := fun _ h => by simp at h
      next_disj := fun _ h => by simp at h
      par_orig := hside.par_orig
      par_edge := hside.par_edge
      par_dist := hside.par_dist }
  have haux := expandLevel_aux_spec hwf hside.vis_iff hside.orig_live hdisj
    front vis par [] hscan0 (fun u hu => (hside.front_iff u).mp hu)
  refine ⟨fun hnone => ?_, haux.2⟩
  rcases haux.1 hnone with ⟨hinv_res, hnbrs_ok⟩
  have hdisj_res : ∀ x, ¬ ( (bidisExpandLevel g front vis otherVis par [] none).1 x = true ∧ otherVis x = true) := by
    intro x ⟨hx1, hx2⟩
    rcases (hinv_res.vis_iff x).mp hx1 with hv | hn
    · exact hdisj x ⟨hv, hx2⟩
    · have := hinv_res.next_disj x hn
      rw [hx2] at this
      contradiction
  have hvis_res : ∀ x, (bidisExpandLevel g front vis otherVis par [] none).1 x = true ↔
      ∃ d ≤ depth + 1, g.ReachableIn d origin x := by
    intro x
    constructor
    · intro hx
      rcases (hinv_res.vis_iff x).mp hx with hv | hn
      · rcases (hside.vis_iff x).mp hv with ⟨d, hd, hr⟩
        exact ⟨d, by omega, hr⟩
      · exact ⟨depth + 1, le_rfl, (hinv_res.next_min x hn).1⟩
    · rintro ⟨d, hd, hr⟩
      by_cases hle : d ≤ depth
      · exact (hinv_res.vis_iff x).mpr (Or.inl ((hside.vis_iff x).mpr ⟨d, hle, hr⟩))
      · have hdeq : d = depth + 1 := by omega
        subst hdeq
        by_cases hex : ∃ d' ≤ depth, g.ReachableIn d' origin x
        · exact (hinv_res.vis_iff x).mpr (Or.inl ((hside.vis_iff x).mpr hex))
        · have hx_min : g.MinDist origin x (depth + 1) :=
            ⟨hr, fun d' hd' hr' => hex ⟨d', by omega, hr'⟩⟩
          rcases minDist_pred hx_min with ⟨u, hu_min, he⟩
          have hu_front : u ∈ front := (hside.front_iff u).mpr hu_min
          exact (hnbrs_ok u hu_front x he.2.1 he.2.2).1
  refine ⟨⟨hside.orig_live, hvis_res, ?_, hinv_res.par_orig, hinv_res.par_edge, hinv_res.par_dist⟩,
    hdisj_res⟩
  intro x
  constructor
  · exact hinv_res.next_min x
  · intro hmin
    have hx_not_prev : vis x = false := by
      by_cases hv : vis x = true
      · rcases (hside.vis_iff x).mp hv with ⟨d, hd, hr⟩
        exact False.elim (hmin.2 d (by omega) hr)
      · exact Bool.eq_false_iff.mpr hv
    have hx_res : (bidisExpandLevel g front vis otherVis par [] none).1 x = true :=
      (hvis_res x).mpr ⟨depth + 1, le_rfl, hmin.1⟩
    rcases (hinv_res.vis_iff x).mp hx_res with hv | hn
    · rw [hx_not_prev] at hv; contradiction
    · exact hn

/-! ### Outer Loop Invariant and Correctness for `bidisLoop` -/

private theorem no_short_path_of_disjoint {g gRev : Graph} (ht : g.IsTranspose gRev)
    {start target df db : Nat} {fwdVis bwdVis : Nat → Bool}
    (hfwd : ∀ x, fwdVis x = true ↔ ∃ d ≤ df, g.ReachableIn d start x)
    (hbwd : ∀ x, bwdVis x = true ↔ ∃ d ≤ db, gRev.ReachableIn d target x)
    (hdisj : ∀ x, ¬ (fwdVis x = true ∧ bwdVis x = true)) :
    ∀ d ≤ df + db, ¬ g.ReachableIn d start target := by
  intro d hd hr
  by_cases hdf : d ≤ df
  · have h1 : fwdVis target = true := (hfwd target).mpr ⟨d, hdf, hr⟩
    have htarg_live : g.live target = true := hr.live_right
    have h2 : bwdVis target = true :=
      (hbwd target).mpr ⟨0, Nat.zero_le _, ReachableIn.zero ((ht.2.1 target).symm ▸ htarg_live)⟩
    exact hdisj target ⟨h1, h2⟩
  · have hgt : df < d := by omega
    -- Split `hr : g.ReachableIn d start target` at step `df`.
    have hsplit : ∀ (k : Nat) {u v : Nat}, df ≤ k → g.ReachableIn k u v →
        ∃ w, g.ReachableIn df u w ∧ g.ReachableIn (k - df) w v := by
      intro k
      induction k with
      | zero =>
          intro u v hle h0
          have hdf0 : df = 0 := by omega
          subst hdf0
          cases h0 with
          | zero hu => exact ⟨u, ReachableIn.zero hu, ReachableIn.zero hu⟩
      | succ k ih =>
          intro u v hle hsucc
          by_cases heq : df = k + 1
          · subst heq
            exact ⟨v, hsucc, by simpa using ReachableIn.zero hsucc.live_right⟩
          · cases hsucc with
            | step hprev he =>
                rename_i w
                rcases ih (by omega) hprev with ⟨m, hm1, hm2⟩
                refine ⟨m, hm1, ?_⟩
                have hsub : k + 1 - df = (k - df) + 1 := by omega
                rw [hsub]
                exact ReachableIn.step hm2 he
    rcases hsplit d (Nat.le_of_lt hgt) hr with ⟨w, hw1, hw2⟩
    have h1 : fwdVis w = true := (hfwd w).mpr ⟨df, le_rfl, hw1⟩
    have hw2_rev : gRev.ReachableIn (d - df) target w := (ht.reachableIn_iff).mpr hw2
    have h2 : bwdVis w = true := (hbwd w).mpr ⟨d - df, by omega, hw2_rev⟩
    exact hdisj w ⟨h1, h2⟩

private theorem sideInv_count_ge {g : Graph} (hwf : g.WellFormed)
    {origin depth : Nat} {vis : Nat → Bool} {par : Nat → Nat} {front : List Nat}
    (hside : SideInv g origin depth vis par front) (hne : front ≠ []) :
    depth + 1 ≤ (List.range g.nodeBound).countP vis := by
  cases hfront : front with
  | nil => contradiction
  | cons u _ =>
      have hu_min : g.MinDist origin u depth := (hside.front_iff u).mp (by simp [hfront])
      have hex := minDist_exists_all_levels hu_min
      choose f hf using hex
      have hmem : ∀ i (hi : i < depth + 1), f i (Nat.lt_succ_iff.mp hi) ∈ List.range g.nodeBound := by
        intro i hi
        have hmin_i := hf i (Nat.lt_succ_iff.mp hi)
        exact List.mem_range.mpr (hwf.1 _ hmin_i.1.live_right)
      have hp : ∀ i (hi : i < depth + 1), vis (f i (Nat.lt_succ_iff.mp hi)) = true := by
        intro i hi
        have hmin_i := hf i (Nat.lt_succ_iff.mp hi)
        exact (hside.vis_iff _).mpr ⟨i, Nat.lt_succ_iff.mp hi, hmin_i.1⟩
      have hinj : ∀ i j (hi : i < depth + 1) (hj : j < depth + 1),
          f i (Nat.lt_succ_iff.mp hi) = f j (Nat.lt_succ_iff.mp hj) → i = j := by
        intro i j hi hj heq
        have hmi := hf i (Nat.lt_succ_iff.mp hi)
        have hmj := hf j (Nat.lt_succ_iff.mp hj)
        rw [heq] at hmi
        exact MinDist.unique hmi hmj
      exact countP_ge_of_witnesses (List.range g.nodeBound) vis (depth + 1)
        (fun i => if hi : i < depth + 1 then f i (Nat.lt_succ_iff.mp hi) else 0)
        (fun i hi => by simp only [hi, ↓reduceDIte]; exact hmem i hi)
        (fun i hi => by simp only [hi, ↓reduceDIte]; exact hp i hi)
        (fun i j hi hj heq => by
          simp only [hi, hj, ↓reduceDIte] at heq
          exact hinj i j hi hj heq)

private theorem sideInv_empty_front_unreachable {g : Graph}
    {origin depth : Nat} {vis : Nat → Bool} {par : Nat → Nat}
    (hside : SideInv g origin depth vis par []) :
    ∀ x, g.Reachable origin x → vis x = true := by
  have hclosed : ∀ u v, vis u = true → g.Edge u v → vis v = true := by
    intro u v hu he
    rcases (hside.vis_iff u).mp hu with ⟨d, hd, hr⟩
    by_cases hlt : d < depth
    · exact (hside.vis_iff v).mpr ⟨d + 1, by omega, ReachableIn.step hr he⟩
    · have hdeq : d = depth := by omega
      rw [hdeq] at hr
      by_cases hex : ∃ d' < depth, g.ReachableIn d' origin u
      · rcases hex with ⟨d', hd', hr'⟩
        exact (hside.vis_iff v).mpr ⟨d' + 1, by omega, ReachableIn.step hr' he⟩
      · have hmin : g.MinDist origin u depth := ⟨hr, fun d' hd' hr' => hex ⟨d', hd', hr'⟩⟩
        have hmem : u ∈ ([] : List Nat) := (hside.front_iff u).mpr hmin
        simp at hmem
  intro x ⟨k, hk⟩
  induction k generalizing x with
  | zero =>
      cases hk with
      | zero hu => exact (hside.vis_iff _).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hu⟩
  | succ k ih =>
      cases hk with
      | step hprev he => exact hclosed _ _ (ih _ hprev) he

private theorem minDist_lt_nodeBound {g : Graph} (hwf : g.WellFormed)
    {u v d : Nat} (h : g.MinDist u v d) : d < g.nodeBound := by
  have hex := minDist_exists_all_levels h
  choose f hf using hex
  have hle : d + 1 ≤ (List.range g.nodeBound).countP (fun _ => true) := by
    apply countP_ge_of_witnesses (List.range g.nodeBound) (fun _ => true) (d + 1)
      (fun i => if hi : i < d + 1 then f i (by omega) else 0)
    · intro i hi
      simp only [hi, ↓reduceDIte]
      exact List.mem_range.mpr (hwf.1 _ (hf i (by omega)).1.live_right)
    · intro _ _; rfl
    · intro i j hi hj heq
      simp only [hi, hj, ↓reduceDIte] at heq
      have hmi := hf i (by omega)
      have hmj := hf j (by omega)
      rw [heq] at hmi
      exact MinDist.unique hmi hmj
  simp only [List.countP_true, List.length_range] at hle
  omega

private theorem bidisLoop_spec {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev)
    {start target : Nat} :
    ∀ (fuel depth : Nat) (fwdVis bwdVis : Nat → Bool)
      (fwdPar bwdPar : Nat → Nat) (fwdFront bwdFront : List Nat),
      SideInv g start depth fwdVis fwdPar fwdFront →
      SideInv gRev target depth bwdVis bwdPar bwdFront →
      (∀ x, ¬ (fwdVis x = true ∧ bwdVis x = true)) →
      depth + fuel = g.nodeBound →
      match bidisLoop g gRev fuel fwdVis bwdVis fwdPar bwdPar fwdFront bwdFront with
      | none => ¬ g.Reachable start target
      | some (meet, fPar, bPar) =>
          ∃ (df db : Nat) (fVis bVis : Nat → Bool),
            g.MinDist start meet df ∧
            gRev.MinDist target meet db ∧
            g.MinDist start target (df + db) ∧
            df + db < g.nodeBound ∧
            fVis meet = true ∧ bVis meet = true ∧
            fVis start = true ∧ bVis target = true ∧
            fPar start = g.nodeBound ∧ bPar target = g.nodeBound ∧
            (∀ x, fVis x = true → x ≠ start → fVis (fPar x) = true ∧ g.Edge (fPar x) x) ∧
            (∀ x d, fVis x = true → g.MinDist start x d → d > 0 → g.MinDist start (fPar x) (d - 1)) ∧
            (∀ x, bVis x = true → x ≠ target → bVis (bPar x) = true ∧ gRev.Edge (bPar x) x) ∧
            (∀ x d, bVis x = true → gRev.MinDist target x d → d > 0 → gRev.MinDist target (bPar x) (d - 1)) := by
  intro fuel
  induction fuel with
  | zero =>
      intro depth fwdVis bwdVis fwdPar bwdPar fwdFront bwdFront hfwd hbwd hdisj hsum
      simp only [bidisLoop]
      by_cases hf_empty : fwdFront = []
      · subst hf_empty
        intro hr
        rcases hr with ⟨k, hk⟩
        have h1 := sideInv_empty_front_unreachable hfwd target ⟨k, hk⟩
        have h2 : bwdVis target = true :=
          (hbwd.vis_iff target).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hbwd.orig_live⟩
        exact hdisj target ⟨h1, h2⟩
      · by_cases hb_empty : bwdFront = []
        · subst hb_empty
          intro hr
          have hr_rev : gRev.Reachable target start := (ht.reachable_iff).mpr hr
          have h2 := sideInv_empty_front_unreachable hbwd start hr_rev
          have h1 : fwdVis start = true :=
            (hfwd.vis_iff start).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hfwd.orig_live⟩
          exact hdisj start ⟨h1, h2⟩
        · exfalso
          have hc1 := sideInv_count_ge hwf hfwd hf_empty
          have hc2 := sideInv_count_ge hwfRev hbwd hb_empty
          have hle := countP_disjoint_le g.nodeBound fwdVis bwdVis hdisj
          rw [ht.1] at hc2
          omega
  | succ fuel ih =>
      intro depth fwdVis bwdVis fwdPar bwdPar fwdFront bwdFront hfwd hbwd hdisj hsum
      simp only [bidisLoop]
      by_cases hcond : (fwdFront.isEmpty || bwdFront.isEmpty) = true
      · simp only [hcond, ↓reduceIte]
        rcases Bool.or_eq_true_iff.mp hcond with hf | hb
        · have hfnil : fwdFront = [] := List.isEmpty_iff.mp hf
          subst hfnil
          intro hr
          have h1 := sideInv_empty_front_unreachable hfwd target hr
          have h2 : bwdVis target = true :=
            (hbwd.vis_iff target).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hbwd.orig_live⟩
          exact hdisj target ⟨h1, h2⟩
        · have hbnil : bwdFront = [] := List.isEmpty_iff.mp hb
          subst hbnil
          intro hr
          have hr_rev : gRev.Reachable target start := (ht.reachable_iff).mpr hr
          have h2 := sideInv_empty_front_unreachable hbwd start hr_rev
          have h1 : fwdVis start = true :=
            (hfwd.vis_iff start).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hfwd.orig_live⟩
          exact hdisj start ⟨h1, h2⟩
      · have hcond_f : (fwdFront.isEmpty || bwdFront.isEmpty) = false := Bool.eq_false_iff.mpr hcond
        simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
        have hf_exp := expandLevel_spec hwf hfwd hdisj
        cases hfr : (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).2.2.2 with
        | some meet =>
            rcases hf_exp.2 meet hfr with ⟨hm_min, hm_bwd, hfp_orig, hfp_edge, hfp_dist, hm_fwd⟩
            rcases (hbwd.vis_iff meet).mp hm_bwd with ⟨db, hdb_le, hdb_reach⟩
            have hno_short := no_short_path_of_disjoint ht hfwd.vis_iff hbwd.vis_iff hdisj
            have hst_reach : g.ReachableIn ((depth + 1) + db) start target :=
              ReachableIn.trans hm_min.1 ((ht.reachableIn_iff).mp hdb_reach)
            have hst_min : g.MinDist start target ((depth + 1) + db) := by
              refine ⟨hst_reach, fun d' hd' hr' => ?_⟩
              exact hno_short d' (by omega) hr'
            have hdb_min : gRev.MinDist target meet db := by
              refine ⟨hdb_reach, fun d' hd' hr' => ?_⟩
              have hr_st := ReachableIn.trans hm_min.1 ((ht.reachableIn_iff).mp hr')
              exact hno_short ((depth + 1) + d') (by omega) hr_st
            have hlt_bnd := minDist_lt_nodeBound hwf hst_min
            have hf_start : (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 start = true :=
              bidisExpandLevel_vis_mono g fwdFront fwdVis bwdVis fwdPar [] none start
                ((hfwd.vis_iff start).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hfwd.orig_live⟩)
            have hb_targ : bwdVis target = true :=
              (hbwd.vis_iff target).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hbwd.orig_live⟩
            exact ⟨depth + 1, db,
              (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1, bwdVis,
              hm_min, hdb_min, hst_min, hlt_bnd, hm_fwd, hm_bwd, hf_start, hb_targ,
              hfp_orig, by simpa [ht.1] using hbwd.par_orig,
              hfp_edge, hfp_dist,
              by simpa [ht.1] using hbwd.par_edge, by simpa [ht.1] using hbwd.par_dist⟩
        | none =>
            rcases hf_exp.1 hfr with ⟨hfwd', hdisj'⟩
            have hdisj'_rev : ∀ x, ¬ (bwdVis x = true ∧
                (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 x = true) :=
              fun x ⟨h1, h2⟩ => hdisj' x ⟨h2, h1⟩
            have hb_exp := expandLevel_spec hwfRev hbwd hdisj'_rev
            cases hbr : (bidisExpandLevel gRev bwdFront bwdVis
                (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 bwdPar [] none).2.2.2 with
            | some meet =>
                rcases hb_exp.2 meet hbr with ⟨hm_min, hm_fwd, hbp_orig, hbp_edge, hbp_dist, hm_bwd⟩
                rcases (hfwd'.vis_iff meet).mp hm_fwd with ⟨df, hdf_le, hdf_reach⟩
                have hno_short := no_short_path_of_disjoint ht hfwd'.vis_iff hbwd.vis_iff hdisj'
                have hst_reach : g.ReachableIn (df + (depth + 1)) start target :=
                  ReachableIn.trans hdf_reach ((ht.reachableIn_iff).mp hm_min.1)
                have hst_min : g.MinDist start target (df + (depth + 1)) := by
                  refine ⟨hst_reach, fun d' hd' hr' => ?_⟩
                  exact hno_short d' (by omega) hr'
                have hdf_min : g.MinDist start meet df := by
                  refine ⟨hdf_reach, fun d' hd' hr' => ?_⟩
                  have hr_st := ReachableIn.trans hr' ((ht.reachableIn_iff).mp hm_min.1)
                  exact hno_short (d' + (depth + 1)) (by omega) hr_st
                have hlt_bnd := minDist_lt_nodeBound hwf hst_min
                have hf_start : (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 start = true :=
                  (hfwd'.vis_iff start).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hfwd.orig_live⟩
                have hb_targ : (bidisExpandLevel gRev bwdFront bwdVis
                    (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 bwdPar [] none).1 target = true :=
                  bidisExpandLevel_vis_mono gRev bwdFront bwdVis _ bwdPar [] none target
                    ((hbwd.vis_iff target).mpr ⟨0, Nat.zero_le _, ReachableIn.zero hbwd.orig_live⟩)
                exact ⟨df, depth + 1,
                  (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1,
                  (bidisExpandLevel gRev bwdFront bwdVis
                    (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 bwdPar [] none).1,
                  hdf_min, hm_min, hst_min, hlt_bnd, hm_fwd, hm_bwd, hf_start, hb_targ,
                  hfwd'.par_orig, by simpa [ht.1] using hbp_orig,
                  hfwd'.par_edge, hfwd'.par_dist,
                  by simpa [ht.1] using hbp_edge, by simpa [ht.1] using hbp_dist⟩
            | none =>
                rcases hb_exp.1 hbr with ⟨hbwd', hdisj''⟩
                have hdisj_next : ∀ x, ¬ ((bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 x = true ∧
                    (bidisExpandLevel gRev bwdFront bwdVis
                      (bidisExpandLevel g fwdFront fwdVis bwdVis fwdPar [] none).1 bwdPar [] none).1 x = true) :=
                  fun x ⟨h1, h2⟩ => hdisj'' x ⟨h2, h1⟩
                exact ih (depth + 1) _ _ _ _ _ _ hfwd' hbwd' hdisj_next (by omega)

/-! ### Main Bidirectional Search Theorems -/

/-- A missing or removed start node yields `none`. -/
theorem bidis_missing_start {g gRev : Graph} {start target : Nat}
    (h : g.live start = false) :
    bidis g gRev start target = none := by
  simp [bidis, h]

/-- A missing or removed target node yields `none`. -/
theorem bidis_missing_target {g gRev : Graph} {start target : Nat}
    (h : g.live target = false) :
    bidis g gRev start target = none := by
  simp [bidis, h]

/-- When `start = target` and live, `bidis` returns `some [start]`. -/
theorem bidis_same_node {g gRev : Graph} {start : Nat}
    (h : g.live start = true) :
    bidis g gRev start start = some [start] := by
  simp [bidis, h]

private theorem sideInv_init {g : Graph} {origin : Nat}
    (horig : g.live origin = true) :
    SideInv g origin 0 (fun x => x == origin) (fun _ => g.nodeBound) [origin] where
  orig_live := horig
  vis_iff := by
    intro x
    simp only [beq_iff_eq]
    constructor
    · intro hx; subst hx; exact ⟨0, le_rfl, ReachableIn.zero horig⟩
    · rintro ⟨d, hd, hr⟩
      have hd0 : d = 0 := by omega
      subst hd0
      cases hr with
      | zero _ => rfl
  front_iff := by
    intro x
    simp only [List.mem_singleton]
    constructor
    · intro hx; subst hx
      exact ⟨ReachableIn.zero horig, fun d' hd' _ => by omega⟩
    · intro hmin
      cases hmin.1 with
      | zero _ => rfl
  par_orig := rfl
  par_edge := by
    intro x hx hne
    simp only [beq_iff_eq] at hx
    exact absurd hx hne
  par_dist := by
    intro x d hx hmin hd_pos
    simp only [beq_iff_eq] at hx
    subst hx
    exact absurd (ReachableIn.zero horig) (fun h => hmin.2 0 hd_pos h)

private theorem bidis_init_spec {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev)
    {start target : Nat} :
    (∀ p, bidis g gRev start target = some p →
      g.ValidPath p ∧ p.head? = some start ∧ p.getLast? = some target ∧
      g.MinDist start target (p.length - 1)) ∧
    (bidis g gRev start target = none → ¬ g.Reachable start target) := by
  unfold bidis
  by_cases hs : g.live start = true
  · by_cases htg : g.live target = true
    · have hcond : (!g.live start || !g.live target) = false := by simp [hs, htg]
      simp only [hcond, Bool.false_eq_true, ↓reduceIte]
      by_cases heq : start = target
      · subst heq
        simp only [↓reduceIte]
        refine ⟨fun p hp => ?_, fun h => by simp at h⟩
        simp only [Option.some.injEq] at hp
        subst hp
        refine ⟨hs, rfl, rfl, ReachableIn.zero hs, fun _ hd _ => by simp at hd⟩
      · simp only [heq, ↓reduceIte]
        have hfwd0 := sideInv_init hs
        have htg_rev : gRev.live target = true := (ht.2.1 target).symm ▸ htg
        have hbwd0 := sideInv_init htg_rev
        have hdisj0 : ∀ x, ¬ ((x == start) = true ∧ (x == target) = true) := by
          intro x ⟨h1, h2⟩
          simp only [beq_iff_eq] at h1 h2
          exact heq (h1.symm.trans h2)
        have hloop := bidisLoop_spec hwf hwfRev ht g.nodeBound 0
          (fun x => x == start) (fun x => x == target)
          (fun _ => g.nodeBound) (fun _ => g.nodeBound)
          [start] [target] hfwd0 (by simpa [ht.1] using hbwd0) hdisj0 (by omega)
        cases hres : bidisLoop g gRev g.nodeBound (fun x => x == start) (fun x => x == target)
            (fun _ => g.nodeBound) (fun _ => g.nodeBound) [start] [target] with
        | none =>
            rw [hres] at hloop
            simp only []
            exact ⟨fun _ h => by simp at h, fun _ => hloop⟩
        | some val =>
            rcases val with ⟨meet, fPar, bPar⟩
            rw [hres] at hloop
            rcases hloop with ⟨df, db, fVis, bVis, hm_fwd, hm_bwd, hst_min, hlt_bnd,
              hm_fv, hm_bv, hf_s, hb_t, hfp_s, hbp_t, hfp_e, hfp_d, hbp_e, hbp_d⟩
            simp only []
            have hf_follow := followParent_spec hwf start fPar fVis hs hfp_s hf_s hfp_e hfp_d
              g.nodeBound df meet [] hm_fv hm_fwd (by omega)
            rcases hf_follow with ⟨revPrefix, hrev_eq, hrev_len, hrev_head, hrev_last, hrev_vp⟩
            rw [List.nil_append] at hrev_eq
            have hpref_ne : revPrefix.reverse ≠ [] := by
              intro hnil
              have := congrArg List.length hnil
              simp [hrev_len] at this
            have hpref_head : revPrefix.reverse.head? = some start := by
              rw [List.head?_reverse, hrev_last]
            have hpref_last : revPrefix.reverse.getLast? = some meet := by
              rw [List.getLast?_reverse, hrev_head]
            have hpref_len : revPrefix.reverse.length = df + 1 := by
              simp [hrev_len]
            have hpref_eq : (followParent fPar g.nodeBound g.nodeBound meet []).reverse =
                revPrefix.reverse := by
              rw [hrev_eq]
            have hb_follow := followParent_bwd_spec hwf hwfRev ht target bPar bVis htg
              (by simpa [ht.1] using hbp_t) hb_t
              (by simpa [ht.1] using hbp_e) (by simpa [ht.1] using hbp_d)
              (g.nodeBound - revPrefix.reverse.length) db meet revPrefix.reverse
              hm_bv hm_bwd (by rw [hpref_len]; exact Nat.le_sub_of_add_le' (by omega))
              hpref_ne hpref_last hrev_vp
            refine ⟨fun p hp => ?_, fun h => by simp at h⟩
            simp only [Option.some.injEq] at hp
            subst hp
            rw [hpref_eq]
            rcases hb_follow with ⟨hvp, hhead, hlast, hlen⟩
            refine ⟨hvp, by rw [hhead, hpref_head], hlast, ?_⟩
            have hlen_sub : (followParent bPar g.nodeBound (g.nodeBound - revPrefix.reverse.length)
                (bPar meet) revPrefix.reverse).length - 1 = df + db := by
              rw [hlen, hpref_len]; omega
            rw [hlen_sub]
            exact hst_min
    · have htg_f : g.live target = false := Bool.eq_false_iff.mpr htg
      have hcond : (!g.live start || !g.live target) = true := by simp [htg_f]
      simp only [hcond, ↓reduceIte]
      refine ⟨fun _ h => by simp at h, fun _ hr => ?_⟩
      have := hr.live_right
      rw [htg_f] at this
      contradiction
  · have hs_f : g.live start = false := Bool.eq_false_iff.mpr hs
    have hcond : (!g.live start || !g.live target) = true := by simp [hs_f]
    simp only [hcond, ↓reduceIte]
    refine ⟨fun _ h => by simp at h, fun _ hr => ?_⟩
    have := hr.live_left
    rw [hs_f] at this
    contradiction

/-- Every path returned by `bidis` is a valid directed path from `start` to `target`. -/
theorem bidis_some_valid_path {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev)
    {start target : Nat} {p : List Nat}
    (h : bidis g gRev start target = some p) :
    g.ValidPath p ∧ p.head? = some start ∧ p.getLast? = some target := by
  have hspec := (bidis_init_spec hwf hwfRev ht).1 p h
  exact ⟨hspec.1, hspec.2.1, hspec.2.2.1⟩

/-- Every path returned by `bidis` is an unweighted shortest path (`MinDist`). -/
theorem bidis_some_shortest {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev)
    {start target : Nat} {p : List Nat}
    (h : bidis g gRev start target = some p) :
    g.MinDist start target (p.length - 1) :=
  ((bidis_init_spec hwf hwfRev ht).1 p h).2.2.2

/-- `bidis` returns `some` if and only if `target` is reachable from `start`. -/
theorem bidis_isSome_iff_reachable {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev)
    {start target : Nat} :
    (bidis g gRev start target).isSome ↔ g.Reachable start target := by
  cases h : bidis g gRev start target with
  | none =>
      simp only [Option.isSome_none, Bool.false_eq_true, false_iff]
      exact (bidis_init_spec hwf hwfRev ht).2 h
  | some p =>
      simp only [Option.isSome_some, true_iff]
      exact ⟨p.length - 1, (bidis_some_shortest hwf hwfRev ht h).1⟩

/-- Every path returned by `bidisCsr` is a valid directed path from `start` to `target`. -/
theorem bidisCsr_some_valid_path {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph)
    {start target : Nat} {p : List Nat}
    (h : bidisCsr c cRev start target = some p) :
    c.toGraph.ValidPath p ∧ p.head? = some start ∧ p.getLast? = some target :=
  bidis_some_valid_path (CsrGraph.toGraph_wellFormed hc) (CsrGraph.toGraph_wellFormed hcRev) ht h

/-- Every path returned by `bidisCsr` is an unweighted shortest path (`MinDist`). -/
theorem bidisCsr_some_shortest {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph)
    {start target : Nat} {p : List Nat}
    (h : bidisCsr c cRev start target = some p) :
    c.toGraph.MinDist start target (p.length - 1) :=
  bidis_some_shortest (CsrGraph.toGraph_wellFormed hc) (CsrGraph.toGraph_wellFormed hcRev) ht h

/-- `bidisCsr` returns `some` if and only if `target` is reachable from `start`. -/
theorem bidisCsr_isSome_iff_reachable {c cRev : CsrGraph}
    (hc : c.WellFormed) (hcRev : cRev.WellFormed) (ht : c.toGraph.IsTranspose cRev.toGraph)
    {start target : Nat} :
    (bidisCsr c cRev start target).isSome ↔ c.toGraph.Reachable start target :=
  bidis_isSome_iff_reachable (CsrGraph.toGraph_wellFormed hc) (CsrGraph.toGraph_wellFormed hcRev) ht

end GraphinaVerification

end