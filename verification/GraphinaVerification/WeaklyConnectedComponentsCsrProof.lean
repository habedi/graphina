module

public import Aeneas
public import WeaklyConnectedComponentsCsr
public import GraphinaVerification.WeaklyConnectedComponents
public import GraphinaVerification.BfsCsrProof

@[expose] public section

namespace GraphinaVerification

open Aeneas Aeneas.Std Result ControlFlow
open GraphinaWeaklyConnectedComponentsCsr.community.connected_components

/-! ### Helper Lemmas -/

private def wccEdgesOnlyCsr (edges : Slice Std.Usize) (live : Slice Bool) : CsrGraph where
  offsets := #[]
  edges := (edges.val.map (·.val)).toArray
  live := live.val.toArray

private theorem wcc_mem_enqueueNeighbors_subset (g : Graph) (nbrs : List Nat)
    (vis : Nat → Bool) (acc : List Nat) :
    ∀ {w}, w ∈ (enqueueNeighbors g nbrs vis acc).2 → w ∈ acc ∨ w ∈ nbrs := by
  induction nbrs generalizing vis acc with
  | nil =>
      intro w hw
      simp [enqueueNeighbors] at hw
      exact Or.inl hw
  | cons a rest ih =>
      intro w hw
      simp only [enqueueNeighbors] at hw
      split at hw
      · rcases ih _ _ hw with h | h
        · rcases List.mem_append.mp h with ha | heq
          · exact Or.inl ha
          · simp only [List.mem_singleton] at heq; subst heq; exact Or.inr List.mem_cons_self
        · exact Or.inr (List.mem_cons_of_mem a h)
      · rcases ih _ _ hw with h | h
        · exact Or.inl h
        · exact Or.inr (List.mem_cons_of_mem a h)

private theorem wcc_enqueueNeighbors_cons (g : Graph) (a : Nat) (rest : List Nat)
    (vis : Nat → Bool) (acc : List Nat) :
    enqueueNeighbors g (a :: rest) vis acc =
      let r1 := enqueueNeighbors g [a] vis acc
      enqueueNeighbors g rest r1.1 r1.2 := by
  simp only [enqueueNeighbors]
  split <;> rfl

private theorem wcc_enqueueNeighbors_append (g : Graph) (l₁ l₂ : List Nat)
    (vis : Nat → Bool) (acc : List Nat) :
    enqueueNeighbors g (l₁ ++ l₂) vis acc =
      let r1 := enqueueNeighbors g l₁ vis acc
      enqueueNeighbors g l₂ r1.1 r1.2 := by
  induction l₁ generalizing vis acc with
  | nil => simp [enqueueNeighbors]
  | cons a rest ih =>
      simp only [List.cons_append, enqueueNeighbors]
      split
      · exact ih _ _
      · exact ih _ _

private theorem wcc_enqueueNeighbors_acc (g : Graph) (nbrs : List Nat)
    (vis : Nat → Bool) (acc : List Nat) :
    let r1 := enqueueNeighbors g nbrs vis acc
    let r0 := enqueueNeighbors g nbrs vis []
    r1.1 = r0.1 ∧ r1.2 = acc ++ r0.2 := by
  induction nbrs generalizing vis acc with
  | nil => simp [enqueueNeighbors]
  | cons a rest ih =>
      simp only [enqueueNeighbors]
      split
      · have ih1 := ih (fun x => if x = a then true else vis x) (acc ++ [a])
        have ih0 := ih (fun x => if x = a then true else vis x) [a]
        simp only [List.nil_append] at ih1 ih0 ⊢
        exact ⟨by rw [ih1.1, ih0.1], by rw [ih1.2, ih0.2, List.append_assoc]⟩
      · exact ih vis acc

private theorem wcc_enqueueNeighbors_or_prev (g : Graph) (nbrs : List Nat)
    (prevVis localVis : Nat → Bool) (acc : List Nat)
    (hdisj : ∀ v ∈ nbrs, g.live v = true → prevVis v = false) :
    let r1 := enqueueNeighbors g nbrs (fun x => prevVis x || localVis x) acc
    let r2 := enqueueNeighbors g nbrs localVis acc
    r1.2 = r2.2 ∧ (∀ x, r1.1 x = (prevVis x || r2.1 x)) := by
  induction nbrs generalizing localVis acc with
  | nil => simp [enqueueNeighbors]
  | cons v rest ih =>
      simp only [enqueueNeighbors]
      have hrest : ∀ w ∈ rest, g.live w = true → prevVis w = false :=
        fun w hw hl => hdisj w (List.mem_cons_of_mem v hw) hl
      by_cases hlive : g.live v = true
      · have hprev_v : prevVis v = false := hdisj v List.mem_cons_self hlive
        by_cases hloc : localVis v = true
        · have hcond1 : (g.live v && !(prevVis v || localVis v)) = false := by
            simp [hlive, hprev_v, hloc]
          have hcond2 : (g.live v && !localVis v) = false := by
            simp [hlive, hloc]
          simp only [hcond1, hcond2, Bool.false_eq_true, ↓reduceIte]
          exact ih localVis acc hrest
        · have hloc_f : localVis v = false := Bool.eq_false_iff.mpr hloc
          have hcond1 : (g.live v && !(prevVis v || localVis v)) = true := by
            simp [hlive, hprev_v, hloc_f]
          have hcond2 : (g.live v && !localVis v) = true := by
            simp [hlive, hloc_f]
          simp only [hcond1, hcond2, ↓reduceIte]
          have ih' := ih (fun x => if x = v then true else localVis x) (acc ++ [v]) hrest
          have hfun : (fun x => if x = v then true else (prevVis x || localVis x)) =
              (fun x => prevVis x || (if x = v then true else localVis x)) := by
            funext x
            by_cases hxv : x = v
            · subst hxv; simp
            · simp [hxv]
          rw [hfun]
          exact ih'
      · have hlive_f : g.live v = false := Bool.eq_false_iff.mpr hlive
        simp only [hlive_f, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
        exact ih localVis acc hrest

private theorem wcc_bfsLoop_or_prev (g : Graph) (hwf : g.WellFormed) :
    ∀ (fuel : Nat) (prevVis localVis : Nat → Bool) (queue acc : List Nat),
      (∀ u v, g.Edge u v → prevVis u = false → prevVis v = false) →
      (∀ u ∈ queue, g.live u = true ∧ prevVis u = false) →
      bfsLoop g fuel (fun x => prevVis x || localVis x) queue acc =
        bfsLoop g fuel localVis queue acc := by
  intro fuel
  induction fuel with
  | zero =>
      intro prevVis localVis queue acc _ _
      simp [bfsLoop]
  | succ fuel ih =>
      intro prevVis localVis queue acc hclosed hq
      cases queue with
      | nil => simp [bfsLoop]
      | cons u rest =>
          simp only [bfsLoop]
          have hu_live : g.live u = true := (hq u List.mem_cons_self).1
          have hu_prev : prevVis u = false := (hq u List.mem_cons_self).2
          have hnbrs_prev : ∀ v ∈ g.neighbors u, g.live v = true → prevVis v = false := by
            intro v hv hvl
            exact hclosed u v ⟨hu_live, hv, hvl⟩ hu_prev
          have henq := wcc_enqueueNeighbors_or_prev g (g.neighbors u) prevVis localVis [] hnbrs_prev
          have henq_eq : (enqueueNeighbors g (g.neighbors u) (fun x => prevVis x || localVis x) []).2 =
              (enqueueNeighbors g (g.neighbors u) localVis []).2 := henq.1
          rw [henq_eq]
          have hvis_eq : (enqueueNeighbors g (g.neighbors u) (fun x => prevVis x || localVis x) []).1 =
              fun x => prevVis x || (enqueueNeighbors g (g.neighbors u) localVis []).1 x := by
            funext x; exact henq.2 x
          rw [hvis_eq]
          apply ih prevVis (enqueueNeighbors g (g.neighbors u) localVis []).1
          · exact hclosed
          · intro w hw
            rcases List.mem_append.mp hw with hw_rest | hw_new
            · exact hq w (List.mem_cons_of_mem u hw_rest)
            · have hmem : w ∈ g.neighbors u := by
                rcases wcc_mem_enqueueNeighbors_subset g (g.neighbors u) localVis [] hw_new with h | h
                · simp at h
                · exact h
              have hwl : g.live w = true := hwf.2 u w hu_live hmem
              exact ⟨hwl, hnbrs_prev w hmem hwl⟩

private theorem wcc_drop_range_eq_cons {n k : Nat} (hk : k < n) :
    (List.range n).drop k = k :: (List.range n).drop (k + 1) := by
  have hlen : k < (List.range n).length := by simp [hk]
  have h := List.drop_eq_getElem_cons hlen
  simpa using h

/-! ### Inner Scan Loops (`loop0_loop0_loop0` and `loop0_loop0_loop1`) -/

private structure WccInnerInv (live : Slice Bool) (prevVis : Nat → Bool)
    (visited : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize) : Prop where
  vis_len : visited.val.length = live.val.length
  comp_count : comp.val.length ≤ countTrue visited.val
  comp_live : ∀ x ∈ comp.val, x.val < live.val.length ∧ live.val[x.val]! = true
  comp_nodup : comp.val.Nodup
  comp_disj : ∀ x ∈ comp.val, prevVis x.val = false
  vis_iff : ∀ x, visitedFn visited x = true ↔ prevVis x = true ∨ ∃ y ∈ comp.val, y.val = x

private theorem wcc_inner_step_preserves {live : Slice Bool} {prevVis : Nat → Bool}
    {visited : alloc.vec.Vec Bool} {comp comp2 : alloc.vec.Vec Std.Usize} {v : Std.Usize}
    (hinv : WccInnerInv live prevVis visited comp)
    (hv_lt : v.val < live.val.length)
    (hv_live : live.val[v.val] = true)
    (hv_false : visited.val[v.val]'(by rw [hinv.vis_len]; exact hv_lt) = false)
    (hcomp2 : comp2.val = comp.val ++ [v]) :
    WccInnerInv live prevVis (visited.set v true) comp2 := by
  have hv_vis : v.val < visited.val.length := by rw [hinv.vis_len]; exact hv_lt
  have hv_not_prev : prevVis v.val = false := by
    by_cases hp : prevVis v.val = true
    · have hvis := (hinv.vis_iff v.val).mpr (Or.inl hp)
      simp [visitedFn, hv_vis, hv_false] at hvis
    · exact Bool.eq_false_iff.mpr hp
  have hv_not_mem : v ∉ comp.val := by
    intro hmem
    have hvis : visitedFn visited v.val = true := (hinv.vis_iff v.val).mpr (Or.inr ⟨v, hmem, rfl⟩)
    simp [visitedFn, hv_vis, hv_false] at hvis
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
  · simp [hinv.vis_len]
  · simp only [hcomp2, List.length_append, List.length_singleton, alloc.vec.Vec.set_val_eq]
    rw [countTrue_set_true_of_false visited.val v.val hv_vis hv_false]
    have := hinv.comp_count
    omega
  · intro x hx
    rw [hcomp2] at hx
    rcases List.mem_append.mp hx with hx | hxs
    · exact hinv.comp_live x hx
    · simp only [List.mem_singleton] at hxs
      subst hxs
      exact ⟨hv_lt, by simp [hv_lt, hv_live]⟩
  · rw [hcomp2]
    exact List.nodup_append.mpr ⟨hinv.comp_nodup, List.nodup_singleton v,
      fun a ha b hb hab => by simp at hb; subst hb hab; exact hv_not_mem ha⟩
  · intro x hx
    rw [hcomp2] at hx
    rcases List.mem_append.mp hx with hx | hxs
    · exact hinv.comp_disj x hx
    · simp only [List.mem_singleton] at hxs
      subst hxs
      exact hv_not_prev
  · intro x
    rw [visitedFn_set_eq hv_vis, hcomp2]
    constructor
    · intro hx
      split at hx
      · rename_i hxeq
        subst hxeq
        exact Or.inr ⟨v, by simp, rfl⟩
      · rcases (hinv.vis_iff x).mp hx with hp | ⟨y, hy, rfl⟩
        · exact Or.inl hp
        · exact Or.inr ⟨y, by simp [hy], rfl⟩
    · rintro (hp | ⟨y, hy, rfl⟩)
      · split
        · rfl
        · exact (hinv.vis_iff x).mpr (Or.inl hp)
      · rcases List.mem_append.mp hy with hy | hys
        · split
          · rfl
          · exact (hinv.vis_iff y.val).mpr (Or.inr ⟨y, hy, rfl⟩)
        · simp only [List.mem_singleton] at hys
          subst hys
          simp

private theorem wcc_loop2_spec
    (edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (prevVis : Nat → Bool)
    (visited : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize)
    (idx end_e : Std.Usize)
    (hinv : WccInnerInv live prevVis visited comp) :
    weakly_connected_components_csr_loop0_loop0_loop0 edges live n visited comp idx end_e ⦃ res =>
      WccInnerInv live prevVis res.1 res.2 ∧
      countTrue visited.val ≤ countTrue res.1.val ∧
      comp.val.length ≤ res.2.val.length ∧
      let c := wccEdgesOnlyCsr edges live
      let enq := enqueueNeighbors c.toGraph
        (sliceList c.edges idx.val (min end_e.val edges.val.length))
        (visitedFn visited) []
      (∀ x, visitedFn res.1 x = enq.1 x) ∧
      res.2.val.map (·.val) = comp.val.map (·.val) ++ enq.2 ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (vis, cmp, i) =>
      WccInnerInv live prevVis vis cmp ∧
      countTrue visited.val ≤ countTrue vis.val ∧
      comp.val.length ≤ cmp.val.length ∧
      let c := wccEdgesOnlyCsr edges live
      let enq_rem := enqueueNeighbors c.toGraph
        (sliceList c.edges i.val (min end_e.val edges.val.length))
        (visitedFn vis) []
      let enq_all := enqueueNeighbors c.toGraph
        (sliceList c.edges idx.val (min end_e.val edges.val.length))
        (visitedFn visited) []
      (∀ x, enq_rem.1 x = enq_all.1 x) ∧
      cmp.val.map (·.val) ++ enq_rem.2 = comp.val.map (·.val) ++ enq_all.2
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, i) => edges.val.length - i.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      WccInnerInv live prevVis res.1 res.2 ∧
      countTrue visited.val ≤ countTrue res.1.val ∧
      comp.val.length ≤ res.2.val.length ∧
      let c := wccEdgesOnlyCsr edges live
      let enq := enqueueNeighbors c.toGraph
        (sliceList c.edges idx.val (min end_e.val edges.val.length))
        (visitedFn visited) []
      (∀ x, visitedFn res.1 x = enq.1 x) ∧
      res.2.val.map (·.val) = comp.val.map (·.val) ++ enq.2)
    (fun (vis, cmp, i) =>
      weakly_connected_components_csr_loop0_loop0_loop0.body edges live n end_e vis cmp i)
    (visited, comp, idx)
  apply hloop
  · rintro ⟨vis, cmp, i⟩ ⟨hi_inv, hi_ct, hi_len, hi_vis, hi_ord⟩
    unfold weakly_connected_components_csr_loop0_loop0_loop0.body
    by_cases h1 : i < end_e
    · simp only [h1, ↓reduceIte]
      have hlen : (Slice.len edges).val = edges.val.length := by simp [Slice.len]
      by_cases h2 : i < Slice.len edges
      · simp only [h2, ↓reduceIte]
        have hi_lt_edges : i.val < edges.val.length := by
          have : i.val < (Slice.len edges).val := h2
          omega
        have hi_lt_min : i.val < min end_e.val edges.val.length := by
          have : i.val < end_e.val := h1
          omega
        have hslice : sliceList (wccEdgesOnlyCsr edges live).edges
            i.val (min end_e.val edges.val.length) =
            (edges.val[i.val]).val ::
              sliceList (wccEdgesOnlyCsr edges live).edges
                (i.val + 1) (min end_e.val edges.val.length) := by
          have hsz : i.val < (wccEdgesOnlyCsr edges live).edges.size := by
            simp [wccEdgesOnlyCsr, hi_lt_edges]
          have heq := sliceList_succ_of_lt hi_lt_min hsz
          simpa [wccEdgesOnlyCsr, hi_lt_edges] using heq
        apply WP.spec_bind (Slice.index_usize_spec edges i hi_lt_edges)
        intro v hv
        have hi1_bnd : i.val + 1 ≤ Usize.max := by
          have hmax : edges.val.length ≤ Usize.max := edges.property
          omega
        have hbranch :
            (if v < n then
              do
                let b ← Slice.index_usize live v
                if b then
                  let b1 ←
                    alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) vis v
                  if b1 then ok (vis, cmp)
                  else
                    let (_, index_mut_back) ←
                      alloc.vec.Vec.index_mut (core.slice.index.SliceIndexUsizeSlice Bool) vis v
                    let cmp2 ← alloc.vec.Vec.push cmp v
                    let vis2 := index_mut_back true
                    ok (vis2, cmp2)
                else ok (vis, cmp)
            else ok (vis, cmp)) ⦃ p =>
              WccInnerInv live prevVis p.1 p.2 ∧
              countTrue visited.val ≤ countTrue p.1.val ∧
              comp.val.length ≤ p.2.val.length ∧
              let enq1 := enqueueNeighbors (wccEdgesOnlyCsr edges live).toGraph [v.val]
                (visitedFn vis) []
              (∀ x, visitedFn p.1 x = enq1.1 x) ∧
              p.2.val.map (·.val) = cmp.val.map (·.val) ++ enq1.2 ⦄ := by
          by_cases hvn : v < n
          · simp only [hvn, ↓reduceIte]
            have hv_lt : v.val < live.val.length := by
              have : v.val < n.val := hvn
              omega
            apply WP.spec_bind (Slice.index_usize_spec live v hv_lt)
            intro b hb
            subst hb
            by_cases hblive : live.val[v.val] = true
            · simp only [hblive, ↓reduceIte]
              have hv_vis : v.val < vis.length := by
                change v.val < vis.val.length
                rw [hi_inv.vis_len]
                exact hv_lt
              simp only [alloc.vec.Vec.index_slice_index]
              apply WP.spec_bind (alloc.vec.Vec.index_usize_spec vis v hv_vis)
              intro b1 hb1
              subst hb1
              have hv_vis_val : v.val < vis.val.length := hv_vis
              by_cases hbvis : vis.val[v.val]'hv_vis_val = true
              · simp only [hbvis, ↓reduceIte, WP.spec_ok]
                refine ⟨hi_inv, hi_ct, hi_len, ?_, ?_⟩
                · intro x
                  rw [enqueueNeighbors_singleton]
                  have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                      !visitedFn vis v.val) = false := by
                    simp [visitedFn, hv_vis_val, hbvis]
                  simp [hcond]
                · rw [enqueueNeighbors_singleton]
                  have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                      !visitedFn vis v.val) = false := by
                    simp [visitedFn, hv_vis_val, hbvis]
                  simp [hcond]
              · have hbvis_f : vis.val[v.val]'hv_vis_val = false := Bool.eq_false_iff.mpr hbvis
                simp only [hbvis_f, Bool.false_eq_true, ↓reduceIte]
                simp only [alloc.vec.Vec.index_mut_slice_index]
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec vis v hv_vis)
                rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
                have hpush_len : cmp.val.length < Usize.max := by
                  have hct := countTrue_set_true_of_false vis.val v.val hv_vis_val hbvis_f
                  have hle := countTrue_le_length (vis.val.set v.val true)
                  simp only [List.length_set] at hle
                  have hlive_max : live.val.length ≤ Usize.max := live.property
                  have hvis_l : vis.val.length = live.val.length := hi_inv.vis_len
                  have hcmp_c : cmp.val.length ≤ countTrue vis.val := hi_inv.comp_count
                  omega
                apply WP.spec_bind (alloc.vec.Vec.push_spec cmp v hpush_len)
                intro cmp2 hcmp2
                rw [WP.spec_ok]
                have hct := countTrue_set_true_of_false vis.val v.val hv_vis_val hbvis_f
                refine ⟨wcc_inner_step_preserves hi_inv hv_lt hblive hbvis_f hcmp2,
                  by simp only [alloc.vec.Vec.set_val_eq]; omega,
                  by rw [hcmp2, List.length_append, List.length_singleton]; omega, ?_, ?_⟩
                · intro x
                  rw [visitedFn_set_eq hv_vis_val, enqueueNeighbors_singleton]
                  have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                      !visitedFn vis v.val) = true := by
                    simp [wccEdgesOnlyCsr, CsrGraph.toGraph, CsrGraph.liveFn, hv_lt, hblive,
                      visitedFn, hv_vis_val, hbvis_f]
                  simp [hcond]
                · rw [enqueueNeighbors_singleton]
                  have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                      !visitedFn vis v.val) = true := by
                    simp [wccEdgesOnlyCsr, CsrGraph.toGraph, CsrGraph.liveFn, hv_lt, hblive,
                      visitedFn, hv_vis_val, hbvis_f]
                  simp [hcond, hcmp2]
            · have hblive_f : live.val[v.val] = false := Bool.eq_false_iff.mpr hblive
              simp only [hblive_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
              refine ⟨hi_inv, hi_ct, hi_len, ?_, ?_⟩
              · intro x
                rw [enqueueNeighbors_singleton]
                have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                    !visitedFn vis v.val) = false := by
                  simp [wccEdgesOnlyCsr, CsrGraph.toGraph, CsrGraph.liveFn, hv_lt, hblive_f]
                simp [hcond]
              · rw [enqueueNeighbors_singleton]
                have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                    !visitedFn vis v.val) = false := by
                  simp [wccEdgesOnlyCsr, CsrGraph.toGraph, CsrGraph.liveFn, hv_lt, hblive_f]
                simp [hcond]
          · simp only [hvn, ↓reduceIte, WP.spec_ok]
            have hnot_lt : ¬ v.val < live.val.length := by
              have : ¬ v.val < n.val := hvn
              omega
            refine ⟨hi_inv, hi_ct, hi_len, ?_, ?_⟩
            · intro x
              rw [enqueueNeighbors_singleton]
              have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                  !visitedFn vis v.val) = false := by
                simp [wccEdgesOnlyCsr, CsrGraph.toGraph, CsrGraph.liveFn, hnot_lt]
              simp [hcond]
            · rw [enqueueNeighbors_singleton]
              have hcond : ((wccEdgesOnlyCsr edges live).toGraph.live v.val &&
                  !visitedFn vis v.val) = false := by
                simp [wccEdgesOnlyCsr, CsrGraph.toGraph, CsrGraph.liveFn, hnot_lt]
              simp [hcond]
        apply WP.spec_bind hbranch
        rintro ⟨vis1, cmp1⟩ ⟨h1_inv, h1_ct, h1_len, h1_vis, h1_ord⟩
        have hi1 : i + 1#usize ⦃ i1 => i1.val = i.val + 1 ⦄ := by
          step
          omega
        apply WP.spec_bind hi1
        intro i1 hi1_eq
        rw [WP.spec_ok]
        refine ⟨⟨h1_inv, h1_ct, h1_len, ?_, ?_⟩, ?_⟩
        · intro x
          have hstep := wcc_enqueueNeighbors_cons (wccEdgesOnlyCsr edges live).toGraph
            v.val
            (sliceList (wccEdgesOnlyCsr edges live).edges (i.val + 1)
              (min end_e.val edges.val.length))
            (visitedFn vis) []
          have h1_vis_fn : visitedFn vis1 =
              (enqueueNeighbors (wccEdgesOnlyCsr edges live).toGraph [v.val]
                (visitedFn vis) []).1 := by
            funext y; exact h1_vis y
          have htail := wcc_enqueueNeighbors_acc (wccEdgesOnlyCsr edges live).toGraph
            (sliceList (wccEdgesOnlyCsr edges live).edges (i.val + 1)
              (min end_e.val edges.val.length))
            (visitedFn vis1)
            (enqueueNeighbors (wccEdgesOnlyCsr edges live).toGraph [v.val]
              (visitedFn vis) []).2
          rw [hi1_eq]
          rw [← hi_vis x]
          rw [hslice, ← congrArg UScalar.val hv]
          rw [hstep]
          dsimp only
          rw [← h1_vis_fn]
          exact congrFun htail.1.symm x
        · have hstep := wcc_enqueueNeighbors_cons (wccEdgesOnlyCsr edges live).toGraph
            v.val
            (sliceList (wccEdgesOnlyCsr edges live).edges (i.val + 1)
              (min end_e.val edges.val.length))
            (visitedFn vis) []
          have h1_vis_fn : visitedFn vis1 =
              (enqueueNeighbors (wccEdgesOnlyCsr edges live).toGraph [v.val]
                (visitedFn vis) []).1 := by
            funext y; exact h1_vis y
          have htail := wcc_enqueueNeighbors_acc (wccEdgesOnlyCsr edges live).toGraph
            (sliceList (wccEdgesOnlyCsr edges live).edges (i.val + 1)
              (min end_e.val edges.val.length))
            (visitedFn vis1)
            (enqueueNeighbors (wccEdgesOnlyCsr edges live).toGraph [v.val]
              (visitedFn vis) []).2
          rw [hi1_eq, h1_ord, List.append_assoc, ← htail.2, h1_vis_fn, ← hstep,
            congrArg UScalar.val hv, ← hslice]
          exact hi_ord
        · dsimp only [measure]
          omega
      · simp only [h2, ↓reduceIte, WP.spec_ok]
        have hi_ge : edges.val.length ≤ i.val := by
          have : ¬ i.val < (Slice.len edges).val := h2
          omega
        have hmin_le : min end_e.val edges.val.length ≤ i.val := by omega
        have hnil : sliceList (wccEdgesOnlyCsr edges live).edges
            i.val (min end_e.val edges.val.length) = [] :=
          sliceList_empty_of_le hmin_le
        rw [hnil] at hi_vis hi_ord
        simp only [enqueueNeighbors, List.append_nil] at hi_vis hi_ord
        exact ⟨hi_inv, hi_ct, hi_len, hi_vis, hi_ord⟩
    · simp only [h1, ↓reduceIte, WP.spec_ok]
      have hi_ge : end_e.val ≤ i.val := by
        have : ¬ i.val < end_e.val := h1
        omega
      have hmin_le : min end_e.val edges.val.length ≤ i.val := by omega
      have hnil : sliceList (wccEdgesOnlyCsr edges live).edges
          i.val (min end_e.val edges.val.length) = [] :=
        sliceList_empty_of_le hmin_le
      rw [hnil] at hi_vis hi_ord
      simp only [enqueueNeighbors, List.append_nil] at hi_vis hi_ord
      exact ⟨hi_inv, hi_ct, hi_len, hi_vis, hi_ord⟩
  · refine ⟨hinv, Nat.le_refl _, Nat.le_refl _, ?_, ?_⟩
    · intro _; rfl
    · rfl

private theorem wcc_loop3_spec
    (rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (prevVis : Nat → Bool)
    (visited : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize)
    (ridx rend_e : Std.Usize)
    (hinv : WccInnerInv live prevVis visited comp) :
    weakly_connected_components_csr_loop0_loop0_loop1 rev_edges live n visited comp ridx rend_e ⦃ res =>
      WccInnerInv live prevVis res.1 res.2 ∧
      countTrue visited.val ≤ countTrue res.1.val ∧
      comp.val.length ≤ res.2.val.length ∧
      let c := wccEdgesOnlyCsr rev_edges live
      let enq := enqueueNeighbors c.toGraph
        (sliceList c.edges ridx.val (min rend_e.val rev_edges.val.length))
        (visitedFn visited) []
      (∀ x, visitedFn res.1 x = enq.1 x) ∧
      res.2.val.map (·.val) = comp.val.map (·.val) ++ enq.2 ⦄ := by
  -- Identical to `wcc_loop2_spec` since `loop0_loop0_loop1` has the exact same body.
  have heq :
      weakly_connected_components_csr_loop0_loop0_loop1 rev_edges live n visited comp ridx rend_e =
      weakly_connected_components_csr_loop0_loop0_loop0 rev_edges live n visited comp ridx rend_e :=
    rfl
  rw [heq]
  exact wcc_loop2_spec rev_edges live n hn prevVis visited comp ridx rend_e hinv

/-! ### Inner BFS Loop (`weakly_connected_components_csr_loop0_loop0`) -/

private theorem wcc_loop1_total
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hroff : n.val < rev_offsets.val.length)
    (prevVis : Nat → Bool)
    (visited : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize) (head : Std.Usize)
    (hinv : WccInnerInv live prevVis visited comp)
    (hhead : head.val ≤ comp.val.length)
    (hne : comp.val ≠ []) :
    weakly_connected_components_csr_loop0_loop0 offsets edges rev_offsets rev_edges live n visited comp head ⦃ res =>
      WccInnerInv live prevVis res.1 res.2 ∧
      countTrue visited.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, c, h) =>
      WccInnerInv live prevVis v c ∧
      countTrue visited.val ≤ countTrue v.val ∧
      h.val ≤ c.val.length ∧
      c.val ≠ []
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, h) => live.val.length - h.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => WccInnerInv live prevVis res.1 res.2 ∧ countTrue visited.val ≤ countTrue res.1.val ∧ res.2.val ≠ [])
    (fun (v, c, h) =>
      weakly_connected_components_csr_loop0_loop0.body offsets edges rev_offsets rev_edges live n v c h)
    (visited, comp, head)
  apply hloop
  · rintro ⟨v, c, h⟩ ⟨hcur_inv, hcur_ct, hcur_h, hcur_ne⟩
    unfold weakly_connected_components_csr_loop0_loop0.body
    have hc_le_n : c.val.length ≤ live.val.length := by
      have := hcur_inv.comp_count
      have := countTrue_le_length v.val
      rw [hcur_inv.vis_len] at this
      omega
    have hc_len : (alloc.vec.Vec.len c).val = c.val.length := by simp [alloc.vec.Vec.len]
    by_cases hh_lt : h < alloc.vec.Vec.len c
    · simp only [hh_lt, ↓reduceIte]
      have hh_lt_c : h.val < c.length := by
        change h.val < c.val.length
        have : h.val < (alloc.vec.Vec.len c).val := hh_lt
        omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec c h hh_lt_c)
      intro u hu
      subst hu
      have hu_live : c.val[h.val].val < live.val.length ∧ live.val[c.val[h.val].val]! = true :=
        hcur_inv.comp_live (c.val[h.val]) (List.getElem_mem hh_lt_c)
      have hh1 : h + 1#usize ⦃ h1 => h1.val = h.val + 1 ⦄ := by
        have hmax : live.val.length ≤ Usize.max := live.property
        step; omega
      apply WP.spec_bind hh1
      intro h1 hh1_eq
      have hu_off : (c.val[h.val]).val < offsets.length := by
        change (c.val[h.val]).val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets (c.val[h.val]) hu_off)
      intro idx _
      have hu1 : c.val[h.val] + 1#usize ⦃ i1 => i1.val = (c.val[h.val]).val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i1 hi1_eq
      have hi1_off : i1.val < offsets.length := by
        change i1.val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i1 hi1_off)
      intro end_e _
      have hinner := wcc_loop2_spec edges live n hn prevVis v c idx end_e hcur_inv
      apply WP.spec_bind hinner
      rintro ⟨v1, c1⟩ ⟨h1_inv, h1_ct, h1_len, _, _⟩
      dsimp only at h1_inv h1_ct h1_len
      have hu_roff : (c.val[h.val]).val < rev_offsets.length := by
        change (c.val[h.val]).val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets (c.val[h.val]) hu_roff)
      intro ridx _
      have hu2 : c.val[h.val] + 1#usize ⦃ i2 => i2.val = (c.val[h.val]).val + 1 ⦄ := by
        have hmax : rev_offsets.val.length ≤ Usize.max := rev_offsets.property
        step; omega
      apply WP.spec_bind hu2
      intro i2 hi2_eq
      have hi2_off : i2.val < rev_offsets.length := by
        change i2.val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets i2 hi2_off)
      intro rend_e _
      have hinner2 := wcc_loop3_spec rev_edges live n hn prevVis v1 c1 ridx rend_e h1_inv
      apply WP.spec_bind hinner2
      rintro ⟨v2, c2⟩ ⟨h2_inv, h2_ct, h2_len, _, _⟩
      dsimp only at h2_inv h2_ct h2_len
      change ok (cont (v2, c2, h1)) ⦃ _ ⦄
      rw [WP.spec_ok]
      have h2_ne : c2.val ≠ [] := by
        intro hnil
        rw [hnil] at h2_len
        simp only [List.length_nil] at h2_len
        have : c.val.length = 0 := by omega
        exact hcur_ne (List.eq_nil_of_length_eq_zero this)
      have hh_lt_val : h.val < c.val.length := by simpa using hh_lt_c
      have hh_lt_live : h.val < live.val.length := by omega
      refine ⟨⟨h2_inv, Nat.le_trans hcur_ct (Nat.le_trans h1_ct h2_ct), by omega, h2_ne⟩, ?_⟩
      dsimp only [measure]
      omega
    · simp only [hh_lt, ↓reduceIte, WP.spec_ok]
      exact ⟨hcur_inv, hcur_ct, hcur_ne⟩
  · exact ⟨hinv, Nat.le_refl _, hhead, hne⟩

private theorem wcc_loop1_refines
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hroff : n.val < rev_offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (prevVis : Nat → Bool)
    (visited : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize) (head : Std.Usize)
    (hinv : WccInnerInv live prevVis visited comp)
    (hhead : head.val ≤ comp.val.length)
    (hne : comp.val ≠ []) :
    weakly_connected_components_csr_loop0_loop0 offsets edges rev_offsets rev_edges live n visited comp head ⦃ res =>
      WccInnerInv live prevVis res.1 res.2 ∧
      countTrue visited.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ∧
      res.2.val.map (·.val) =
        bfsLoop ((slicesToCsr offsets edges live).toGraph.symmetrize
            (slicesToCsr rev_offsets rev_edges live).toGraph)
          (live.val.length - head.val)
          (visitedFn visited) ((comp.val.drop head.val).map (·.val))
          ((comp.val.take head.val).map (·.val)) ⦄ := by
  let g := (slicesToCsr offsets edges live).toGraph
  let gRev := (slicesToCsr rev_offsets rev_edges live).toGraph
  let gSym := g.symmetrize gRev
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, c, h) =>
      WccInnerInv live prevVis v c ∧
      countTrue visited.val ≤ countTrue v.val ∧
      h.val ≤ c.val.length ∧
      c.val ≠ [] ∧
      bfsLoop gSym (live.val.length - h.val) (visitedFn v)
        ((c.val.drop h.val).map (·.val)) ((c.val.take h.val).map (·.val)) =
      bfsLoop gSym (live.val.length - head.val) (visitedFn visited)
        ((comp.val.drop head.val).map (·.val)) ((comp.val.take head.val).map (·.val))
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, h) => live.val.length - h.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      WccInnerInv live prevVis res.1 res.2 ∧
      countTrue visited.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ∧
      res.2.val.map (·.val) =
        bfsLoop gSym (live.val.length - head.val) (visitedFn visited)
          ((comp.val.drop head.val).map (·.val)) ((comp.val.take head.val).map (·.val)))
    (fun (v, c, h) =>
      weakly_connected_components_csr_loop0_loop0.body offsets edges rev_offsets rev_edges live n v c h)
    (visited, comp, head)
  apply hloop
  · rintro ⟨v, c, h⟩ ⟨hcur_inv, hcur_ct, hcur_h, hcur_ne, hcur_bfs⟩
    unfold weakly_connected_components_csr_loop0_loop0.body
    have hc_le_n : c.val.length ≤ live.val.length := by
      have := hcur_inv.comp_count
      have := countTrue_le_length v.val
      rw [hcur_inv.vis_len] at this
      omega
    have hc_len : (alloc.vec.Vec.len c).val = c.val.length := by simp [alloc.vec.Vec.len]
    by_cases hh_lt : h < alloc.vec.Vec.len c
    · simp only [hh_lt, ↓reduceIte]
      have hh_lt_c : h.val < c.length := by
        change h.val < c.val.length
        have : h.val < (alloc.vec.Vec.len c).val := hh_lt
        omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec c h hh_lt_c)
      intro u hu
      subst hu
      have hu_live : c.val[h.val].val < live.val.length ∧ live.val[c.val[h.val].val]! = true :=
        hcur_inv.comp_live (c.val[h.val]) (List.getElem_mem hh_lt_c)
      have hh1 : h + 1#usize ⦃ h1 => h1.val = h.val + 1 ⦄ := by
        have hmax : live.val.length ≤ Usize.max := live.property
        step; omega
      apply WP.spec_bind hh1
      intro h1 hh1_eq
      have hu_off : (c.val[h.val]).val < offsets.length := by
        change (c.val[h.val]).val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets (c.val[h.val]) hu_off)
      intro idx hidx
      have hu1 : c.val[h.val] + 1#usize ⦃ i1 => i1.val = (c.val[h.val]).val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i1 hi1_eq
      have hi1_off : i1.val < offsets.length := by
        change i1.val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i1 hi1_off)
      intro end_e hend_e
      have hinner := wcc_loop2_spec edges live n hn prevVis v c idx end_e hcur_inv
      apply WP.spec_bind hinner
      rintro ⟨v1, c1⟩ ⟨h1_inv, h1_ct, h1_len, h1_vis, h1_ord⟩
      dsimp only at h1_inv h1_ct h1_len h1_vis h1_ord
      have hu_roff : (c.val[h.val]).val < rev_offsets.length := by
        change (c.val[h.val]).val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets (c.val[h.val]) hu_roff)
      intro ridx hridx
      have hu2 : c.val[h.val] + 1#usize ⦃ i2 => i2.val = (c.val[h.val]).val + 1 ⦄ := by
        have hmax : rev_offsets.val.length ≤ Usize.max := rev_offsets.property
        step; omega
      apply WP.spec_bind hu2
      intro i2 hi2_eq
      have hi2_off : i2.val < rev_offsets.length := by
        change i2.val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets i2 hi2_off)
      intro rend_e hrend_e
      have hinner2 := wcc_loop3_spec rev_edges live n hn prevVis v1 c1 ridx rend_e h1_inv
      apply WP.spec_bind hinner2
      rintro ⟨v2, c2⟩ ⟨h2_inv, h2_ct, h2_len, h2_vis, h2_ord⟩
      dsimp only at h2_inv h2_ct h2_len h2_vis h2_ord
      change ok (cont (v2, c2, h1)) ⦃ _ ⦄
      rw [WP.spec_ok]
      have h2_ne : c2.val ≠ [] := by
        intro hnil
        rw [hnil] at h2_len
        simp only [List.length_nil] at h2_len
        have : c.val.length = 0 := by omega
        exact hcur_ne (List.eq_nil_of_length_eq_zero this)
      have hu1_off : (c.val[h.val]).val + 1 < offsets.val.length := by omega
      have hend_le_edges : end_e.val ≤ edges.val.length := by
        have hc_sz : (c.val[h.val]).val + 1 < (slicesToCsr offsets edges live).offsets.size := by
          simp [slicesToCsr, hu1_off]
        have hc_le := hc.2.2.1 ((c.val[h.val]).val + 1) hc_sz
        rw [getElem!_pos (slicesToCsr offsets edges live).offsets _ hc_sz] at hc_le
        have hend_eq : end_e.val = offsets.val[(c.val[h.val]).val + 1].val := by
          rw [hend_e]; simp [hi1_eq]
        rw [hend_eq]
        simpa [slicesToCsr] using hc_le
      have hnbrs : sliceList (wccEdgesOnlyCsr edges live).edges
          idx.val (min end_e.val edges.val.length) = g.neighbors (c.val[h.val]).val := by
        have hidx_eq : idx.val = offsets.val[(c.val[h.val]).val].val := congrArg UScalar.val hidx
        have hend_eq : end_e.val = offsets.val[(c.val[h.val]).val + 1].val := by
          rw [hend_e]; simp [hi1_eq]
        rw [hidx_eq, hend_eq]
        have hsub := sliceList_to_graph_neighbors (live := live) hu1_off
          (by simpa [hend_eq] using hend_le_edges)
        simpa [g, wccEdgesOnlyCsr, slicesToCsr] using hsub
      have hu2_roff : (c.val[h.val]).val + 1 < rev_offsets.val.length := by omega
      have hrend_le_redges : rend_e.val ≤ rev_edges.val.length := by
        have hc_sz : (c.val[h.val]).val + 1 < (slicesToCsr rev_offsets rev_edges live).offsets.size := by
          simp [slicesToCsr, hu2_roff]
        have hc_le := hcRev.2.2.1 ((c.val[h.val]).val + 1) hc_sz
        rw [getElem!_pos (slicesToCsr rev_offsets rev_edges live).offsets _ hc_sz] at hc_le
        have hrend_eq : rend_e.val = rev_offsets.val[(c.val[h.val]).val + 1].val := by
          rw [hrend_e]; simp [hi2_eq]
        rw [hrend_eq]
        simpa [slicesToCsr] using hc_le
      have hrnbrs : sliceList (wccEdgesOnlyCsr rev_edges live).edges
          ridx.val (min rend_e.val rev_edges.val.length) = gRev.neighbors (c.val[h.val]).val := by
        have hridx_eq : ridx.val = rev_offsets.val[(c.val[h.val]).val].val := congrArg UScalar.val hridx
        have hrend_eq : rend_e.val = rev_offsets.val[(c.val[h.val]).val + 1].val := by
          rw [hrend_e]; simp [hi2_eq]
        rw [hridx_eq, hrend_eq]
        have hsub := sliceList_to_graph_neighbors (live := live) hu2_roff
          (by simpa [hrend_eq] using hrend_le_redges)
        simpa [gRev, wccEdgesOnlyCsr, slicesToCsr] using hsub
      have hlive_eq1 : (wccEdgesOnlyCsr edges live).toGraph.live = gSym.live := by
        funext y; simp [gSym, Graph.symmetrize, g, CsrGraph.toGraph, CsrGraph.liveFn,
          wccEdgesOnlyCsr, slicesToCsr]
      have hlive_eq2 : (wccEdgesOnlyCsr rev_edges live).toGraph.live = gSym.live := by
        funext y; simp [gSym, Graph.symmetrize, g, CsrGraph.toGraph, CsrGraph.liveFn,
          wccEdgesOnlyCsr, slicesToCsr]
      have hcongr1 : ∀ (l : List Nat) (vis_fn : Nat → Bool) (acc : List Nat),
          enqueueNeighbors (wccEdgesOnlyCsr edges live).toGraph l vis_fn acc =
          enqueueNeighbors gSym l vis_fn acc := by
        intro l
        induction l with
        | nil => intro vis_fn acc; rfl
        | cons a rest ih =>
            intro vis_fn acc
            simp only [enqueueNeighbors, hlive_eq1]
            split <;> exact ih _ _
      have hcongr2 : ∀ (l : List Nat) (vis_fn : Nat → Bool) (acc : List Nat),
          enqueueNeighbors (wccEdgesOnlyCsr rev_edges live).toGraph l vis_fn acc =
          enqueueNeighbors gSym l vis_fn acc := by
        intro l
        induction l with
        | nil => intro vis_fn acc; rfl
        | cons a rest ih =>
            intro vis_fn acc
            simp only [enqueueNeighbors, hlive_eq2]
            split <;> exact ih _ _
      have hc2_len_ge : c.val.length ≤ (c2.val.map (·.val)).length := by
        rw [List.length_map]; exact Nat.le_trans h1_len h2_len
      have hdrop_h : (c.val.drop h.val).map (·.val) =
          (c.val[h.val]).val :: (c.val.drop (h.val + 1)).map (·.val) := by
        rw [List.drop_eq_getElem_cons hh_lt_c, List.map_cons]
      have h2_ord_full : c2.val.map (·.val) = c.val.map (·.val) ++
          (enqueueNeighbors gSym (gSym.neighbors (c.val[h.val]).val) (visitedFn v) []).2 := by
        have hgSym_nbrs : gSym.neighbors (c.val[h.val]).val =
            g.neighbors (c.val[h.val]).val ++ gRev.neighbors (c.val[h.val]).val := rfl
        rw [hgSym_nbrs, wcc_enqueueNeighbors_append]
        have h1_vis_fn : visitedFn v1 =
            (enqueueNeighbors gSym (g.neighbors (c.val[h.val]).val) (visitedFn v) []).1 := by
          funext x; rw [h1_vis x, hcongr1, hnbrs]
        have hacc := wcc_enqueueNeighbors_acc gSym (gRev.neighbors (c.val[h.val]).val)
          (enqueueNeighbors gSym (g.neighbors (c.val[h.val]).val) (visitedFn v) []).1
          (enqueueNeighbors gSym (g.neighbors (c.val[h.val]).val) (visitedFn v) []).2
        dsimp only at hacc
        rw [hacc.2, ← List.append_assoc, h2_ord, h1_ord, hcongr1, hnbrs, hcongr2, hrnbrs, h1_vis_fn]
      have hvis2_fun : visitedFn v2 =
          (enqueueNeighbors gSym (gSym.neighbors (c.val[h.val]).val) (visitedFn v) []).1 := by
        funext x
        have hgSym_nbrs : gSym.neighbors (c.val[h.val]).val =
            g.neighbors (c.val[h.val]).val ++ gRev.neighbors (c.val[h.val]).val := rfl
        rw [hgSym_nbrs, wcc_enqueueNeighbors_append]
        have h1_vis_fn : visitedFn v1 =
            (enqueueNeighbors gSym (g.neighbors (c.val[h.val]).val) (visitedFn v) []).1 := by
          funext y; rw [h1_vis y, hcongr1, hnbrs]
        have hacc := wcc_enqueueNeighbors_acc gSym (gRev.neighbors (c.val[h.val]).val)
          (enqueueNeighbors gSym (g.neighbors (c.val[h.val]).val) (visitedFn v) []).1
          (enqueueNeighbors gSym (g.neighbors (c.val[h.val]).val) (visitedFn v) []).2
        dsimp only at hacc
        rw [hacc.1, ← h1_vis_fn, h2_vis x, hcongr2, hrnbrs]
      have htake_h1 : (c2.val.take h1.val).map (·.val) =
          (c.val.take h.val).map (·.val) ++ [(c.val[h.val]).val] := by
        rw [hh1_eq, List.map_take, h2_ord_full, List.take_append_of_le_length (by simp; omega),
          ← List.map_take, List.take_succ_eq_append_getElem hh_lt_c, List.map_append, List.map_singleton]
      have hdrop_h1 : (c2.val.drop h1.val).map (·.val) =
          (c.val.drop (h.val + 1)).map (·.val) ++
            (enqueueNeighbors gSym (gSym.neighbors (c.val[h.val]).val) (visitedFn v) []).2 := by
        rw [hh1_eq, List.map_drop, h2_ord_full, List.drop_append_of_le_length (by simp; omega),
          ← List.map_drop]
      have hh_lt_val : h.val < c.val.length := by simpa using hh_lt_c
      have hh_lt_live : h.val < live.val.length := by omega
      have hstep_fuel : live.val.length - h.val = (live.val.length - h1.val) + 1 := by omega
      refine ⟨⟨h2_inv, Nat.le_trans hcur_ct (Nat.le_trans h1_ct h2_ct), by omega, h2_ne, ?_⟩, ?_⟩
      · rw [← hcur_bfs, hstep_fuel, hdrop_h]
        simp only [bfsLoop]
        rw [← hdrop_h1, ← htake_h1, ← hvis2_fun]
      · dsimp only [measure]; omega
    · simp only [hh_lt, ↓reduceIte, WP.spec_ok]
      have hh_eq : h.val = c.val.length := by
        have : ¬ h.val < (alloc.vec.Vec.len c).val := hh_lt
        omega
      have hdrop_nil : (c.val.drop h.val).map (·.val) = [] := by simp [hh_eq]
      have htake_all : (c.val.take h.val).map (·.val) = c.val.map (·.val) := by simp [hh_eq]
      refine ⟨hcur_inv, hcur_ct, hcur_ne, ?_⟩
      rw [← hcur_bfs, hdrop_nil, htake_all]
      cases hrem : live.val.length - h.val <;> simp [bfsLoop]
  · exact ⟨hinv, Nat.le_refl _, hhead, hne, rfl⟩

/-! ### Outer Loop (`weakly_connected_components_csr_loop0`) -/

private structure WccOuterInv (live : Slice Bool) (visited : alloc.vec.Vec Bool)
    (components : alloc.vec.Vec (alloc.vec.Vec Std.Usize)) (start : Std.Usize) : Prop where
  start_le : start.val ≤ live.val.length
  vis_len : visited.val.length = live.val.length
  comps_le_count : components.val.length ≤ countTrue visited.val
  comps_nonempty : ∀ c ∈ components.val, c.val ≠ []
  comps_live : ∀ c ∈ components.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true
  comps_nodup : ∀ c ∈ components.val, c.val.Nodup
  comps_disjoint : components.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val)
  vis_iff : ∀ x, visitedFn visited x = true ↔ ∃ c ∈ components.val, ∃ y ∈ c.val, y.val = x

private theorem wcc_loop0_total
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hroff : n.val < rev_offsets.val.length)
    (visited : alloc.vec.Vec Bool)
    (components : alloc.vec.Vec (alloc.vec.Vec Std.Usize))
    (start : Std.Usize)
    (hinv : WccOuterInv live visited components start) :
    weakly_connected_components_csr_loop0 offsets edges rev_offsets rev_edges live n visited components start ⦃ res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Prop :=
    fun (v, cs, s) => WccOuterInv live v cs s
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Nat :=
    fun (_, _, s) => live.val.length - s.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val))
    (fun (v, cs, s) =>
      weakly_connected_components_csr_loop0.body offsets edges rev_offsets rev_edges live n v cs s)
    (visited, components, start)
  apply hloop
  · rintro ⟨v, cs, s⟩ hcur
    unfold weakly_connected_components_csr_loop0.body
    by_cases hs_lt : s < n
    · simp only [hs_lt, ↓reduceIte]
      have hs_lt_live : s.val < live.val.length := by
        have : s.val < n.val := hs_lt; omega
      have hs1_max : s.val + 1 ≤ Usize.max := by
        have hlive_max : live.val.length ≤ Usize.max := live.property
        omega
      apply WP.spec_bind (Slice.index_usize_spec live s hs_lt_live)
      intro b hb
      subst hb
      by_cases hblive : live.val[s.val] = true
      · simp only [hblive, ↓reduceIte]
        have hs_vis : s.val < v.length := by
          change s.val < v.val.length; rw [hcur.vis_len]; exact hs_lt_live
        simp only [alloc.vec.Vec.index_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v s hs_vis)
        intro b1 hb1
        subst hb1
        have hs_vis_val : s.val < v.val.length := hs_vis
        by_cases hbvis : v.val[s.val]'hs_vis_val = true
        · simp only [hbvis, ↓reduceIte]
          have hs1 : s + 1#usize ⦃ s1 => s1.val = s.val + 1 ⦄ := by
            apply WP.spec_mono (Usize.add_spec hs1_max); intro _ h; exact h
          apply WP.spec_bind hs1
          intro s1 hs1_eq
          rw [WP.spec_ok]
          refine ⟨⟨by omega, hcur.vis_len, hcur.comps_le_count, hcur.comps_nonempty,
            hcur.comps_live, hcur.comps_nodup, hcur.comps_disjoint, hcur.vis_iff⟩, ?_⟩
          dsimp only [measure]; omega
        · have hbvis_f : v.val[s.val]'hs_vis_val = false := Bool.eq_false_iff.mpr hbvis
          simp only [hbvis_f, Bool.false_eq_true, ↓reduceIte]
          simp only [alloc.vec.Vec.index_mut_slice_index]
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v s hs_vis)
          rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
          have hpush_comp : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
            have hlive_max : live.val.length ≤ Usize.max := live.property
            simp; omega
          apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) s hpush_comp)
          intro comp hcomp_val
          have hnew_val : (alloc.vec.Vec.new Std.Usize).val = [] := rfl
          have hcomp_eq : comp.val = [s] := by
            rw [hcomp_val, hnew_val, List.nil_append]
          have hct_s := countTrue_set_true_of_false v.val s.val hs_vis_val hbvis_f
          have hinner_init : WccInnerInv live (visitedFn v) (v.set s true) comp := by
            refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
            · simp [hcur.vis_len]
            · simp only [hcomp_eq, List.length_singleton, alloc.vec.Vec.set_val_eq, hct_s]
              omega
            · intro x hx
              rw [hcomp_eq] at hx
              simp only [List.mem_singleton] at hx
              subst hx
              exact ⟨hs_lt_live, by simp [hs_lt_live, hblive]⟩
            · simp [hcomp_eq]
            · intro x hx
              rw [hcomp_eq] at hx
              simp only [List.mem_singleton] at hx
              subst hx
              simp [visitedFn, hs_vis_val, hbvis_f]
            · intro x
              rw [visitedFn_set_eq hs_vis_val, hcomp_eq]
              simp only [List.mem_singleton]
              constructor
              · intro hx
                split at hx
                · rename_i heq; subst heq; exact Or.inr ⟨s, rfl, rfl⟩
                · exact Or.inl hx
              · rintro (hx | ⟨y, rfl, rfl⟩)
                · split
                  · rfl
                  · exact hx
                · simp
          have hloop1 := wcc_loop1_total offsets edges rev_offsets rev_edges live n hn hoff hroff
            (visitedFn v) (v.set s true) comp 0#usize hinner_init
            (by simp [hcomp_eq]) (by simp [hcomp_eq])
          apply WP.spec_bind hloop1
          rintro ⟨v2, comp1⟩ ⟨h2_inv, h2_ct, h2_ne⟩
          have hcs_push : cs.val.length < Usize.max := by
            have hle := countTrue_le_length v2.val
            rw [h2_inv.vis_len] at hle
            have hlive_max : live.val.length ≤ Usize.max := live.property
            have := hcur.comps_le_count
            simp only [alloc.vec.Vec.set_val_eq, hct_s] at h2_ct
            omega
          apply WP.spec_bind (alloc.vec.Vec.push_spec cs comp1 hcs_push)
          intro cs1 hcs1
          have hs1 : s + 1#usize ⦃ s1 => s1.val = s.val + 1 ⦄ := by
            apply WP.spec_mono (Usize.add_spec hs1_max); intro _ h; exact h
          apply WP.spec_bind hs1
          intro s1 hs1_eq
          rw [WP.spec_ok]
          have hdisj_cs : ∀ c ∈ cs.val, ∀ x, x ∈ c.val → x ∉ comp1.val := by
            intro c hc x hxc hxcomp
            have hx_vis : visitedFn v x.val = true := (hcur.vis_iff x.val).mpr ⟨c, hc, x, hxc, rfl⟩
            have hx_not_vis : visitedFn v x.val = false := h2_inv.comp_disj x hxcomp
            rw [hx_vis] at hx_not_vis
            contradiction
          refine ⟨⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩, ?_⟩
          · omega
          · exact h2_inv.vis_len
          · rw [hcs1, List.length_append, List.length_singleton]
            have := hcur.comps_le_count
            simp only [alloc.vec.Vec.set_val_eq, hct_s] at h2_ct
            omega
          · intro c hc
            rw [hcs1] at hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hcur.comps_nonempty c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact h2_ne
          · intro c hc x hx
            rw [hcs1] at hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hcur.comps_live c h1 x hx
            · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_live x hx
          · intro c hc
            rw [hcs1] at hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hcur.comps_nodup c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_nodup
          · rw [hcs1]
            refine List.pairwise_append.mpr ⟨hcur.comps_disjoint, List.pairwise_singleton _ _, ?_⟩
            intro c hc c' hc'
            simp only [List.mem_singleton] at hc'
            subst hc'
            exact hdisj_cs c hc
          · intro x
            rw [h2_inv.vis_iff x, hcs1]
            constructor
            · rintro (hx | ⟨y, hy, rfl⟩)
              · rcases (hcur.vis_iff x).mp hx with ⟨c, hc, y, hy, rfl⟩
                exact ⟨c, List.mem_append.mpr (Or.inl hc), y, hy, rfl⟩
              · exact ⟨comp1, List.mem_append.mpr (Or.inr List.mem_cons_self), y, hy, rfl⟩
            · rintro ⟨c, hc, y, hy, rfl⟩
              rcases List.mem_append.mp hc with h1 | h2
              · exact Or.inl ((hcur.vis_iff y.val).mpr ⟨c, h1, y, hy, rfl⟩)
              · simp only [List.mem_singleton] at h2; subst h2; exact Or.inr ⟨y, hy, rfl⟩
          · dsimp only [measure]; omega
      · have hblive_f : live.val[s.val] = false := Bool.eq_false_iff.mpr hblive
        simp only [hblive_f, Bool.false_eq_true, ↓reduceIte]
        have hs1 : s + 1#usize ⦃ s1 => s1.val = s.val + 1 ⦄ := by
          apply WP.spec_mono (Usize.add_spec hs1_max); intro _ h; exact h
        apply WP.spec_bind hs1
        intro s1 hs1_eq
        rw [WP.spec_ok]
        refine ⟨⟨by omega, hcur.vis_len, hcur.comps_le_count, hcur.comps_nonempty,
          hcur.comps_live, hcur.comps_nodup, hcur.comps_disjoint, hcur.vis_iff⟩, ?_⟩
        dsimp only [measure]; omega
    · simp only [hs_lt, ↓reduceIte, WP.spec_ok]
      exact ⟨hcur.comps_nonempty, hcur.comps_live, hcur.comps_nodup, hcur.comps_disjoint⟩
  · exact hinv

private theorem wcc_loop0_refines
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hroff : n.val < rev_offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph)
    (visited : alloc.vec.Vec Bool)
    (components : alloc.vec.Vec (alloc.vec.Vec Std.Usize))
    (start : Std.Usize)
    (hinv : WccOuterInv live visited components start)
    (hclosed : ∀ u v, visitedFn visited u = true →
      ((slicesToCsr offsets edges live).toGraph.symmetrize
        (slicesToCsr rev_offsets rev_edges live).toGraph).Edge u v → visitedFn visited v = true) :
    weakly_connected_components_csr_loop0 offsets edges rev_offsets rev_edges live n visited components start ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        connectedComponentsAux
          ((slicesToCsr offsets edges live).toGraph.symmetrize
            (slicesToCsr rev_offsets rev_edges live).toGraph)
          ((List.range live.val.length).drop start.val)
          (visitedFn visited)
          (components.val.map (fun c => c.val.map (·.val))) ⦄ := by
  let g := (slicesToCsr offsets edges live).toGraph
  let gRev := (slicesToCsr rev_offsets rev_edges live).toGraph
  let gSym := g.symmetrize gRev
  have hwf : gSym.WellFormed :=
    Graph.symmetrize_wellFormed (CsrGraph.toGraph_wellFormed hc) (CsrGraph.toGraph_wellFormed hcRev) ht
  have hsym : gSym.Symmetric :=
    Graph.symmetrize_symmetric (CsrGraph.toGraph_wellFormed hc) (CsrGraph.toGraph_wellFormed hcRev) ht
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Prop :=
    fun (v, cs, s) =>
      WccOuterInv live v cs s ∧
      (∀ u w, visitedFn v u = true → gSym.Edge u w → visitedFn v w = true) ∧
      connectedComponentsAux gSym ((List.range live.val.length).drop s.val)
        (visitedFn v) (cs.val.map (fun c => c.val.map (·.val))) =
      connectedComponentsAux gSym ((List.range live.val.length).drop start.val)
        (visitedFn visited) (components.val.map (fun c => c.val.map (·.val)))
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Nat :=
    fun (_, _, s) => live.val.length - s.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      res.val.map (fun c => c.val.map (·.val)) =
        connectedComponentsAux gSym ((List.range live.val.length).drop start.val)
          (visitedFn visited) (components.val.map (fun c => c.val.map (·.val))))
    (fun (v, cs, s) =>
      weakly_connected_components_csr_loop0.body offsets edges rev_offsets rev_edges live n v cs s)
    (visited, components, start)
  apply hloop
  · rintro ⟨v, cs, s⟩ ⟨hcur, hcur_closed, hcur_cc⟩
    unfold weakly_connected_components_csr_loop0.body
    by_cases hs_lt : s < n
    · simp only [hs_lt, ↓reduceIte]
      have hs_lt_live : s.val < live.val.length := by
        have : s.val < n.val := hs_lt; omega
      have hs1_max : s.val + 1 ≤ Usize.max := by
        have hlive_max : live.val.length ≤ Usize.max := live.property
        omega
      have hdrop_s := wcc_drop_range_eq_cons hs_lt_live
      apply WP.spec_bind (Slice.index_usize_spec live s hs_lt_live)
      intro b hb
      subst hb
      by_cases hblive : live.val[s.val] = true
      · simp only [hblive, ↓reduceIte]
        have hs_vis : s.val < v.length := by
          change s.val < v.val.length; rw [hcur.vis_len]; exact hs_lt_live
        simp only [alloc.vec.Vec.index_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v s hs_vis)
        intro b1 hb1
        subst hb1
        have hs_vis_val : s.val < v.val.length := hs_vis
        by_cases hbvis : v.val[s.val]'hs_vis_val = true
        · simp only [hbvis, ↓reduceIte]
          have hs1 : s + 1#usize ⦃ s1 => s1.val = s.val + 1 ⦄ := by
            apply WP.spec_mono (Usize.add_spec hs1_max); intro _ h; exact h
          apply WP.spec_bind hs1
          intro s1 hs1_eq
          rw [WP.spec_ok]
          refine ⟨⟨⟨by omega, hcur.vis_len, hcur.comps_le_count, hcur.comps_nonempty,
            hcur.comps_live, hcur.comps_nodup, hcur.comps_disjoint, hcur.vis_iff⟩,
            hcur_closed, ?_⟩, ?_⟩
          · rw [← hcur_cc, hdrop_s]
            have hvis_s : visitedFn v s.val = true := by simp [visitedFn, hs_vis_val, hbvis]
            have hcond_f : (gSym.live s.val && !visitedFn v s.val) = false := by simp [hvis_s]
            simp only [connectedComponentsAux, hcond_f, Bool.false_eq_true, ↓reduceIte, hs1_eq]
          · dsimp only [measure]; omega
        · have hbvis_f : v.val[s.val]'hs_vis_val = false := Bool.eq_false_iff.mpr hbvis
          simp only [hbvis_f, Bool.false_eq_true, ↓reduceIte]
          simp only [alloc.vec.Vec.index_mut_slice_index]
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v s hs_vis)
          rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
          have hpush_comp : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
            have hlive_max : live.val.length ≤ Usize.max := live.property
            simp; omega
          apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) s hpush_comp)
          intro comp hcomp_val
          have hnew_val : (alloc.vec.Vec.new Std.Usize).val = [] := rfl
          have hcomp_eq : comp.val = [s] := by
            rw [hcomp_val, hnew_val, List.nil_append]
          have hct_s := countTrue_set_true_of_false v.val s.val hs_vis_val hbvis_f
          have hinner_init : WccInnerInv live (visitedFn v) (v.set s true) comp := by
            refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
            · simp [hcur.vis_len]
            · simp only [hcomp_eq, List.length_singleton, alloc.vec.Vec.set_val_eq, hct_s]
              omega
            · intro x hx
              rw [hcomp_eq] at hx
              simp only [List.mem_singleton] at hx
              subst hx
              exact ⟨hs_lt_live, by simp [hs_lt_live, hblive]⟩
            · simp [hcomp_eq]
            · intro x hx
              rw [hcomp_eq] at hx
              simp only [List.mem_singleton] at hx
              subst hx
              simp [visitedFn, hs_vis_val, hbvis_f]
            · intro x
              rw [visitedFn_set_eq hs_vis_val, hcomp_eq]
              simp only [List.mem_singleton]
              constructor
              · intro hx
                split at hx
                · rename_i heq; subst heq; exact Or.inr ⟨s, rfl, rfl⟩
                · exact Or.inl hx
              · rintro (hx | ⟨y, rfl, rfl⟩)
                · split
                  · rfl
                  · exact hx
                · simp
          have hloop1 := wcc_loop1_refines offsets edges rev_offsets rev_edges live n hn hoff hroff
            hc hcRev (visitedFn v) (v.set s true) comp 0#usize hinner_init
            (by simp [hcomp_eq]) (by simp [hcomp_eq])
          apply WP.spec_bind hloop1
          rintro ⟨v2, comp1⟩ ⟨h2_inv, h2_ct, h2_ne, h2_bfs⟩
          have hcs_push : cs.val.length < Usize.max := by
            have hle := countTrue_le_length v2.val
            rw [h2_inv.vis_len] at hle
            have hlive_max : live.val.length ≤ Usize.max := live.property
            have := hcur.comps_le_count
            simp only [alloc.vec.Vec.set_val_eq, hct_s] at h2_ct
            omega
          apply WP.spec_bind (alloc.vec.Vec.push_spec cs comp1 hcs_push)
          intro cs1 hcs1
          have hs1 : s + 1#usize ⦃ s1 => s1.val = s.val + 1 ⦄ := by
            apply WP.spec_mono (Usize.add_spec hs1_max); intro _ h; exact h
          apply WP.spec_bind hs1
          intro s1 hs1_eq
          rw [WP.spec_ok]
          have hdisj_cs : ∀ c ∈ cs.val, ∀ x, x ∈ c.val → x ∉ comp1.val := by
            intro c hc x hxc hxcomp
            have hx_vis : visitedFn v x.val = true := (hcur.vis_iff x.val).mpr ⟨c, hc, x, hxc, rfl⟩
            have hx_not_vis : visitedFn v x.val = false := h2_inv.comp_disj x hxcomp
            rw [hx_vis] at hx_not_vis
            contradiction
          have hs_glive : gSym.live s.val = true := by
            simp [gSym, Graph.symmetrize, g, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr,
              hs_lt_live, hblive]
          have hs_not_vis : visitedFn v s.val = false := by
            simp [visitedFn, hs_vis_val, hbvis_f]
          have hclosed_rev : ∀ u w, gSym.Edge u w → visitedFn v u = false → visitedFn v w = false := by
            intro u w he hu
            by_cases hw : visitedFn v w = true
            · have he' : gSym.Edge w u := ⟨he.2.2, hsym _ _ he.1 he.2.1, he.1⟩
              have hu' := hcur_closed w u hw he'
              rw [hu] at hu'
              contradiction
            · exact Bool.eq_false_iff.mpr hw
          have hcomp1_eq_bfs : comp1.val.map (·.val) = bfs gSym s.val := by
            rw [h2_bfs]
            have h0_val : (0#usize).val = 0 := rfl
            rw [h0_val, Nat.sub_zero, hcomp_eq]
            simp only [List.drop_zero, List.take_zero, List.map_cons, List.map_nil]
            have hvis_set_fn : visitedFn (v.set s true) =
                fun x => visitedFn v x || (x == s.val) := by
              funext x
              rw [visitedFn_set_eq hs_vis_val]
              by_cases hx : x = s.val
              · subst hx; simp
              · simp [hx]
            rw [hvis_set_fn]
            have hnb : gSym.nodeBound = live.val.length := by
              simp [gSym, Graph.symmetrize, g, CsrGraph.toGraph, slicesToCsr]
            simp only [bfs, hs_glive, ↓reduceIte, hnb]
            exact wcc_bfsLoop_or_prev gSym hwf live.val.length (visitedFn v) (fun x => x == s.val)
              [s.val] [] hclosed_rev (fun w hw => by
                simp only [List.mem_singleton] at hw; subst hw; exact ⟨hs_glive, hs_not_vis⟩)
          have hvis2_eq : visitedFn v2 =
              fun x => visitedFn v x || (bfs gSym s.val).elem x := by
            funext x
            rw [← hcomp1_eq_bfs]
            by_cases hx : visitedFn v2 x = true
            · rw [hx]
              symm
              simp only [Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq, List.mem_map]
              rcases (h2_inv.vis_iff x).mp hx with hp | ⟨y, hy, rfl⟩
              · exact Or.inl hp
              · exact Or.inr ⟨y, hy, rfl⟩
            · have hxf : visitedFn v2 x = false := Bool.eq_false_iff.mpr hx
              rw [hxf]
              symm
              apply Bool.eq_false_iff.mpr
              intro hor
              simp only [Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq, List.mem_map] at hor
              have hx_true : visitedFn v2 x = true := by
                apply (h2_inv.vis_iff x).mpr
                rcases hor with hp | ⟨y, hy, rfl⟩
                · exact Or.inl hp
                · exact Or.inr ⟨y, hy, rfl⟩
              rw [hxf] at hx_true
              contradiction
          have hv2_closed : ∀ u w, visitedFn v2 u = true → gSym.Edge u w → visitedFn v2 w = true := by
            intro u w hu he
            rw [hvis2_eq] at hu ⊢
            simp only [Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq] at hu ⊢
            rcases hu with hu_v | hu_bfs
            · exact Or.inl (hcur_closed u w hu_v he)
            · right
              have hreach : gSym.Reachable s.val u := (bfs_mem_iff_reachable hwf hs_glive u).mp hu_bfs
              exact (bfs_mem_iff_reachable hwf hs_glive w).mpr (Graph.Reachable.step hreach he)
          refine ⟨⟨⟨?_, h2_inv.vis_len, ?_, ?_, ?_, ?_, ?_, ?_⟩, hv2_closed, ?_⟩, ?_⟩
          · omega
          · rw [hcs1, List.length_append, List.length_singleton]
            have := hcur.comps_le_count
            simp only [alloc.vec.Vec.set_val_eq, hct_s] at h2_ct
            omega
          · intro c hc
            rw [hcs1] at hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hcur.comps_nonempty c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact h2_ne
          · intro c hc x hx
            rw [hcs1] at hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hcur.comps_live c h1 x hx
            · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_live x hx
          · intro c hc
            rw [hcs1] at hc
            rcases List.mem_append.mp hc with h1 | h2
            · exact hcur.comps_nodup c h1
            · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_nodup
          · rw [hcs1]
            refine List.pairwise_append.mpr ⟨hcur.comps_disjoint, List.pairwise_singleton _ _, ?_⟩
            intro c hc c' hc'
            simp only [List.mem_singleton] at hc'
            subst hc'
            exact hdisj_cs c hc
          · intro x
            rw [h2_inv.vis_iff x, hcs1]
            constructor
            · rintro (hx | ⟨y, hy, rfl⟩)
              · rcases (hcur.vis_iff x).mp hx with ⟨c, hc, y, hy, rfl⟩
                exact ⟨c, List.mem_append.mpr (Or.inl hc), y, hy, rfl⟩
              · exact ⟨comp1, List.mem_append.mpr (Or.inr List.mem_cons_self), y, hy, rfl⟩
            · rintro ⟨c, hc, y, hy, rfl⟩
              rcases List.mem_append.mp hc with h1 | h2
              · exact Or.inl ((hcur.vis_iff y.val).mpr ⟨c, h1, y, hy, rfl⟩)
              · simp only [List.mem_singleton] at h2; subst h2; exact Or.inr ⟨y, hy, rfl⟩
          · rw [← hcur_cc, hdrop_s]
            have hcond_t : (gSym.live s.val && !visitedFn v s.val) = true := by
              simp [hs_glive, hs_not_vis]
            simp only [connectedComponentsAux, hcond_t, ↓reduceIte]
            rw [hvis2_eq, hcs1, List.map_append, List.map_singleton, hcomp1_eq_bfs, hs1_eq]
          · dsimp only [measure]; omega
      · have hblive_f : live.val[s.val] = false := Bool.eq_false_iff.mpr hblive
        simp only [hblive_f, Bool.false_eq_true, ↓reduceIte]
        have hs1 : s + 1#usize ⦃ s1 => s1.val = s.val + 1 ⦄ := by
          apply WP.spec_mono (Usize.add_spec hs1_max); intro _ h; exact h
        apply WP.spec_bind hs1
        intro s1 hs1_eq
        rw [WP.spec_ok]
        refine ⟨⟨⟨by omega, hcur.vis_len, hcur.comps_le_count, hcur.comps_nonempty,
          hcur.comps_live, hcur.comps_nodup, hcur.comps_disjoint, hcur.vis_iff⟩,
          hcur_closed, ?_⟩, ?_⟩
        · rw [← hcur_cc, hdrop_s]
          have hgl : gSym.live s.val = false := by
            simp [gSym, Graph.symmetrize, g, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr,
              hs_lt_live, hblive_f]
          simp only [connectedComponentsAux, hgl, Bool.false_and, Bool.false_eq_true,
            ↓reduceIte, hs1_eq]
        · dsimp only [measure]; omega
    · simp only [hs_lt, ↓reduceIte, WP.spec_ok]
      have hs_eq : s.val = live.val.length := by
        have : ¬ s.val < n.val := hs_lt
        have := hcur.start_le
        omega
      have hdrop_nil : (List.range live.val.length).drop s.val = [] := by
        simp [hs_eq]
      rw [← hcur_cc, hdrop_nil]
      simp [connectedComponentsAux]
  · exact ⟨hinv, hclosed, rfl⟩

/-! ### Top-Level Theorems for Extracted Rust `weakly_connected_components_csr` -/

/--
Extracted Rust `weakly_connected_components_csr` terminates unconditionally without panicking on
any valid slice inputs and returns pairwise-disjoint, duplicate-free, non-empty components of live
nodes.
-/
theorem wcc_csr_total
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ := by
  unfold weakly_connected_components_csr
  let n := Slice.len live
  have hn : n.val = live.val.length := by simp [n, Slice.len]
  by_cases hoff_short : Slice.len offsets ≤ Slice.len live
  · simp only [hoff_short, ↓reduceIte, WP.spec_ok]
    exact ⟨fun _ h => by simp [alloc.vec.Vec.new] at h,
      fun _ h => by simp [alloc.vec.Vec.new] at h,
      fun _ h => by simp [alloc.vec.Vec.new] at h,
      by simp [alloc.vec.Vec.new]⟩
  · simp only [hoff_short, ↓reduceIte]
    by_cases hroff_short : Slice.len rev_offsets ≤ Slice.len live
    · simp only [hroff_short, ↓reduceIte, WP.spec_ok]
      exact ⟨fun _ h => by simp [alloc.vec.Vec.new] at h,
        fun _ h => by simp [alloc.vec.Vec.new] at h,
        fun _ h => by simp [alloc.vec.Vec.new] at h,
        by simp [alloc.vec.Vec.new]⟩
    · simp only [hroff_short, ↓reduceIte]
      have hoff_lt : n.val < offsets.val.length := by
        have : ¬ (Slice.len offsets).val ≤ (Slice.len live).val := hoff_short
        simp [Slice.len] at this; omega
      have hroff_lt : n.val < rev_offsets.val.length := by
        have : ¬ (Slice.len rev_offsets).val ≤ (Slice.len live).val := hroff_short
        simp [Slice.len] at this; omega
      have hclone : core.clone.CloneBool.clone false = ok false := rfl
      apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false n hclone)
      intro visited ⟨hvis_val, _⟩
      have hinv_init : WccOuterInv live visited
          (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)) 0#usize := by
        refine ⟨by simp, by simp [hvis_val, hn], by simp [alloc.vec.Vec.new],
          fun _ h => by simp [alloc.vec.Vec.new] at h,
          fun _ h => by simp [alloc.vec.Vec.new] at h,
          fun _ h => by simp [alloc.vec.Vec.new] at h,
          by simp [alloc.vec.Vec.new], ?_⟩
        intro x
        simp [visitedFn, hvis_val, alloc.vec.Vec.new]
      exact wcc_loop0_total offsets edges rev_offsets rev_edges live n hn hoff_lt hroff_lt visited
        (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)) 0#usize hinv_init

/--
Exact refinement theorem: on any well-formed CSR graph and its transpose CSR graph, extracted Rust
`weakly_connected_components_csr` produces the exact same component lists as
`GraphinaVerification.weaklyConnectedComponentsCsr`.
-/
theorem wcc_csr_refines_spec
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        weaklyConnectedComponentsCsr
          (slicesToCsr offsets edges live)
          (slicesToCsr rev_offsets rev_edges live) ⦄ := by
  unfold weakly_connected_components_csr
  let n := Slice.len live
  have hn : n.val = live.val.length := by simp [n, Slice.len]
  have hsz : offsets.val.length = live.val.length + 1 := by
    have h1 := hc.1; simp only [slicesToCsr] at h1; simpa using h1
  have hrsz : rev_offsets.val.length = live.val.length + 1 := by
    have h1 := hcRev.1; simp only [slicesToCsr] at h1; simpa using h1
  have hoff_not_short : ¬ Slice.len offsets ≤ Slice.len live := by
    intro hle; have hle' : offsets.val.length ≤ live.val.length := by simpa [Slice.len] using hle
    omega
  have hroff_not_short : ¬ Slice.len rev_offsets ≤ Slice.len live := by
    intro hle; have hle' : rev_offsets.val.length ≤ live.val.length := by simpa [Slice.len] using hle
    omega
  simp only [hoff_not_short, hroff_not_short, ↓reduceIte]
  have hoff_lt : n.val < offsets.val.length := by omega
  have hroff_lt : n.val < rev_offsets.val.length := by omega
  have hclone : core.clone.CloneBool.clone false = ok false := rfl
  apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false n hclone)
  intro visited ⟨hvis_val, _⟩
  have hinv_init : WccOuterInv live visited
      (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)) 0#usize := by
    refine ⟨by simp, by simp [hvis_val, hn], by simp [alloc.vec.Vec.new],
      fun _ h => by simp [alloc.vec.Vec.new] at h,
      fun _ h => by simp [alloc.vec.Vec.new] at h,
      fun _ h => by simp [alloc.vec.Vec.new] at h,
      by simp [alloc.vec.Vec.new], ?_⟩
    intro x
    simp [visitedFn, hvis_val, alloc.vec.Vec.new]
  have hclosed_init : ∀ u w, visitedFn visited u = true →
      ((slicesToCsr offsets edges live).toGraph.symmetrize
        (slicesToCsr rev_offsets rev_edges live).toGraph).Edge u w → visitedFn visited w = true := by
    intro u _ hu _
    simp [visitedFn, hvis_val] at hu
  have href := wcc_loop0_refines offsets edges rev_offsets rev_edges live n hn hoff_lt hroff_lt
    hc hcRev ht visited (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)) 0#usize hinv_init hclosed_init
  apply WP.spec_mono href
  intro res hres
  rw [hres]
  have hvis_fn : visitedFn visited = fun _ => false := by
    funext x; simp [visitedFn, hvis_val]
  have hcomps_nil : (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)).val.map
      (fun c => c.val.map (·.val)) = [] := by
    simp [alloc.vec.Vec.new]
  have h0_val : (0#usize).val = 0 := rfl
  have hnb : ((slicesToCsr offsets edges live).toGraph.symmetrize
      (slicesToCsr rev_offsets rev_edges live).toGraph).nodeBound = live.val.length := by
    simp [Graph.symmetrize, CsrGraph.toGraph, slicesToCsr]
  rw [hvis_fn, hcomps_nil, h0_val, List.drop_zero, ← hnb]
  rfl

/-! ### End-to-End Correctness Corollaries on Extracted Rust `weakly_connected_components_csr` -/

theorem wcc_csr_nonempty
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val, c.val ≠ [] ⦄ := by
  apply WP.spec_mono (wcc_csr_total offsets edges rev_offsets rev_edges live)
  intro res hres
  exact hres.1

theorem wcc_csr_nodup
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val, c.val.Nodup ⦄ := by
  apply WP.spec_mono (wcc_csr_total offsets edges rev_offsets rev_edges live)
  intro res hres
  exact hres.2.2.1

theorem wcc_csr_disjoint
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ := by
  apply WP.spec_mono (wcc_csr_total offsets edges rev_offsets rev_edges live)
  intro res hres
  exact hres.2.2.2

theorem wcc_csr_cover
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ u, (slicesToCsr offsets edges live).toGraph.live u = true ↔
        ∃ c ∈ res.val.map (fun c => c.val.map (·.val)), u ∈ c ⦄ := by
  apply WP.spec_mono (wcc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev ht)
  intro res hres u
  rw [hres]
  exact weaklyConnectedComponents_cover (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht u

theorem wcc_csr_same_iff_weakly_reachable
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    weakly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), ∀ u ∈ c, ∀ v,
        v ∈ c ↔
          ((slicesToCsr offsets edges live).toGraph.symmetrize
            (slicesToCsr rev_offsets rev_edges live).toGraph).Reachable u v ⦄ := by
  apply WP.spec_mono (wcc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev ht)
  intro res hres c hc_mem u huc v
  rw [hres] at hc_mem
  exact weaklyConnectedComponents_same_iff_weakly_reachable (CsrGraph.toGraph_wellFormed hc)
    (CsrGraph.toGraph_wellFormed hcRev) ht c hc_mem u huc v

end GraphinaVerification

end