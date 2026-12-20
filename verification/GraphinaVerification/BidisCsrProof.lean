module

public import Aeneas
public import BidisCsr
public import GraphinaVerification.Bidis
public import GraphinaVerification.BfsCsrProof

@[expose] public section

namespace GraphinaVerification

open Aeneas Aeneas.Std Result ControlFlow
open GraphinaBidisCsr.traversal.algorithms

/-! ### Helper Definitions and Lemmas for `BidisCsrProof` -/

/-- Functional view of a parent vector, defaulting out-of-bounds indices to `n`. -/
def parentFn (p : alloc.vec.Vec Std.Usize) (n : Nat) : Nat → Nat :=
  fun x => if h : x < p.val.length then (p.val[x]).val else n

/-- Edge-only CSR wrapper sharing `edges` and `live` without needing `offsets`. -/
def bidisEdgesOnlyCsr (edges : Slice Std.Usize) (live : Slice Bool) : CsrGraph where
  offsets := #[]
  edges := (edges.val.map (·.val)).toArray
  live := live.val.toArray

/-- Side invariant linking `vis`, `par`, and `q` sizes to `live.val.length`. -/
structure BidisSideInv (live : Slice Bool) (vis : alloc.vec.Vec Bool)
    (par : alloc.vec.Vec Std.Usize) (q : alloc.vec.Vec Std.Usize) : Prop where
  vis_len : vis.val.length = live.val.length
  par_len : par.val.length = live.val.length
  q_count : q.val.length = countTrue vis.val
  q_lt : ∀ x ∈ q.val, x.val < live.val.length

theorem BidisSideInv.q_le {live : Slice Bool} {vis : alloc.vec.Vec Bool}
    {par : alloc.vec.Vec Std.Usize} {q : alloc.vec.Vec Std.Usize}
    (h : BidisSideInv live vis par q) : q.val.length ≤ live.val.length := by
  rw [h.q_count, ← h.vis_len]
  exact countTrue_le_length vis.val

theorem parentFn_set_eq {p : alloc.vec.Vec Std.Usize} {n : Nat}
    {v u : Std.Usize} (hv : v.val < p.val.length) :
    ∀ x, parentFn (p.set v u) n x = if x = v.val then u.val else parentFn p n x := by
  intro x
  unfold parentFn
  simp only [alloc.vec.Vec.set_val_eq, List.length_set]
  by_cases hlt : x < p.val.length
  · simp only [hlt, ↓reduceDIte]
    by_cases hxv : x = v.val
    · subst hxv
      simp only [↓reduceIte, List.getElem_set_self]
    · simp only [hxv, ↓reduceIte, List.getElem_set_ne (Ne.symm hxv)]
  · have hxv : x ≠ v.val := by omega
    simp [hlt, hxv]

theorem parentFn_replicate {n : Nat} (v : Std.Usize) (hv : v.val = n)
    {l : List Std.Usize} (hl : l = List.replicate n v) :
    ∀ x, (if h : x < l.length then (l[x]).val else n) = n := by
  intro x
  subst hl
  by_cases hx : x < (List.replicate n v).length
  · simp only [hx, ↓reduceDIte, List.getElem_replicate, hv]
  · simp only [hx, ↓reduceDIte]

theorem bidisEdgesOnlyCsr_congr {edges offsets : Slice Std.Usize} {live : Slice Bool} :
    ∀ (l : List Nat) (vis otherVis : Nat → Bool) (par : Nat → Nat)
      (u : Nat) (acc : List Nat) (m : Option Nat),
      bidisScanNeighbors (bidisEdgesOnlyCsr edges live).toGraph l vis otherVis par u acc m =
      bidisScanNeighbors (slicesToCsr offsets edges live).toGraph l vis otherVis par u acc m := by
  intro l
  induction l with
  | nil =>
      intro vis otherVis par u acc m
      cases m <;> rfl
  | cons a rest ih =>
      intro vis otherVis par u acc m
      cases m with
      | some _ => rfl
      | none =>
          simp only [bidisScanNeighbors]
          have hlive : (bidisEdgesOnlyCsr edges live).toGraph.live a =
              (slicesToCsr offsets edges live).toGraph.live a := rfl
          rw [hlive]
          split
          · split
            · rfl
            · exact ih _ _ _ _ _ _
          · exact ih _ _ _ _ _ _

theorem sliceList_bidis_edges {offsets edges : Slice Std.Usize} {live : Slice Bool}
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (u idx end_e : Std.Usize)
    (hu1_off : u.val + 1 < offsets.val.length)
    (hidx : idx = offsets.val[u.val]'(by omega))
    (hend : end_e = offsets.val[u.val + 1]'hu1_off) :
    sliceList (bidisEdgesOnlyCsr edges live).edges idx.val (min end_e.val edges.val.length) =
      (slicesToCsr offsets edges live).toGraph.neighbors u.val := by
  have hle : offsets.val[u.val + 1].val ≤ edges.val.length := by
    have h := hc.2.2.1 (u.val + 1) (by simpa [slicesToCsr] using hu1_off)
    simpa [slicesToCsr, List.getElem?_eq_getElem hu1_off] using h
  have h1 := sliceList_to_graph_neighbors (offsets := offsets) (edges := edges) (live := live)
    hu1_off hle
  simpa [bidisEdgesOnlyCsr, slicesToCsr, ← hidx, ← hend] using h1

/-! ### Inner Scan Loops (`bidis_csr_loop0_loop0_loop0` and `bidis_csr_loop0_loop1_loop0`) -/

private theorem bidis_scan_fwd_spec
    (edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (bwd_vis : alloc.vec.Vec Bool) (u end_e : Std.Usize)
    (fwd_vis : alloc.vec.Vec Bool) (fwd_parent : alloc.vec.Vec Std.Usize)
    (fwd_queue : alloc.vec.Vec Std.Usize) (meet idx : Std.Usize)
    (prefixLen : Nat)
    (hn : n.val = live.val.length)
    (hbwd_len : bwd_vis.val.length = live.val.length)
    (_hu_n : u.val < live.val.length)
    (hmeet_le : meet.val ≤ n.val)
    (hside : BidisSideInv live fwd_vis fwd_parent fwd_queue)
    (hprefix : prefixLen ≤ fwd_queue.val.length) :
    bidis_csr_loop0_loop0_loop0 edges live n fwd_vis bwd_vis fwd_parent fwd_queue meet u idx end_e ⦃ res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.val ≤ n.val ∧
      prefixLen ≤ res.2.2.1.val.length ∧
      res.2.2.1.val.take prefixLen = fwd_queue.val.take prefixLen ∧
      (meet.val < n.val → res = (fwd_vis, fwd_parent, fwd_queue, meet)) ∧
      (let c0 := bidisEdgesOnlyCsr edges live
       let g0 := c0.toGraph
       let nbrs := sliceList c0.edges idx.val (min end_e.val edges.val.length)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.val = n.val then none else some res.2.2.2.val
       let r := bidisScanNeighbors g0 nbrs (visitedFn fwd_vis) (visitedFn bwd_vis)
                  (parentFn fwd_parent n.val) u.val
                  ((fwd_queue.val.drop prefixLen).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop prefixLen).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2) ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Prop :=
    fun (fv, fp, fq, m, i) =>
      BidisSideInv live fv fp fq ∧
      m.val ≤ n.val ∧
      prefixLen ≤ fq.val.length ∧
      fq.val.take prefixLen = fwd_queue.val.take prefixLen ∧
      (meet.val < n.val → fv = fwd_vis ∧ fp = fwd_parent ∧ fq = fwd_queue ∧ m = meet) ∧
      (let c0 := bidisEdgesOnlyCsr edges live
       let g0 := c0.toGraph
       let nbrs := sliceList c0.edges i.val (min end_e.val edges.val.length)
       let mCur : Option Nat := if m.val = n.val then none else some m.val
       let r := bidisScanNeighbors g0 nbrs (visitedFn fv) (visitedFn bwd_vis)
                  (parentFn fp n.val) u.val ((fq.val.drop prefixLen).map (·.val)) mCur
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let r0 := bidisScanNeighbors g0 (sliceList c0.edges idx.val (min end_e.val edges.val.length))
                   (visitedFn fwd_vis) (visitedFn bwd_vis) (parentFn fwd_parent n.val) u.val
                   ((fwd_queue.val.drop prefixLen).map (·.val)) m0
       (∀ x, r.1 x = r0.1 x) ∧
       (∀ x, r.2.1 x = r0.2.1 x) ∧
       r.2.2.1 = r0.2.2.1 ∧
       r.2.2.2 = r0.2.2.2)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, _, i) => min end_e.val edges.val.length - i.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.val ≤ n.val ∧
      prefixLen ≤ res.2.2.1.val.length ∧
      res.2.2.1.val.take prefixLen = fwd_queue.val.take prefixLen ∧
      (meet.val < n.val → res = (fwd_vis, fwd_parent, fwd_queue, meet)) ∧
      (let c0 := bidisEdgesOnlyCsr edges live
       let g0 := c0.toGraph
       let nbrs := sliceList c0.edges idx.val (min end_e.val edges.val.length)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.val = n.val then none else some res.2.2.2.val
       let r := bidisScanNeighbors g0 nbrs (visitedFn fwd_vis) (visitedFn bwd_vis)
                  (parentFn fwd_parent n.val) u.val
                  ((fwd_queue.val.drop prefixLen).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop prefixLen).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2))
    (fun (fv, fp, fq, m, i) =>
      bidis_csr_loop0_loop0_loop0.body edges live n bwd_vis u end_e fv fp fq m i)
    (fwd_vis, fwd_parent, fwd_queue, meet, idx)
  apply hloop
  · rintro ⟨fv, fp, fq, m, i⟩ ⟨hcur_side, hm_le, hcur_pref, hcur_take, hcur_lt, hcur_eq⟩
    unfold bidis_csr_loop0_loop0_loop0.body
    by_cases hm_eq : m = n
    · simp only [hm_eq, ↓reduceIte]
      by_cases hi_end : i < end_e
      · simp only [hi_end, ↓reduceIte]
        by_cases hi_edges : i < edges.len
        · simp only [hi_edges, ↓reduceIte]
          have hi_lt : i.val < edges.val.length := by scalar_tac
          have hi_lt_min : i.val < min end_e.val edges.val.length := by scalar_tac
          have hslice : sliceList (bidisEdgesOnlyCsr edges live).edges i.val (min end_e.val edges.val.length) =
              (edges.val[i.val]).val :: sliceList (bidisEdgesOnlyCsr edges live).edges (i.val + 1)
                (min end_e.val edges.val.length) := by
            have hsz : i.val < (bidisEdgesOnlyCsr edges live).edges.size := by
              simp [bidisEdgesOnlyCsr, hi_lt]
            have heq := sliceList_succ_of_lt hi_lt_min hsz
            simpa [bidisEdgesOnlyCsr, hi_lt] using heq
          apply WP.spec_bind (Slice.index_usize_spec edges i hi_lt)
          intro v hv
          have hstep :
              (if v < n then do
                  let b ← Slice.index_usize live v
                  if b then
                    let b1 ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) fv v
                    if b1 then ok (fv, fp, fq, n)
                    else
                      let (_, index_mut_back) ← alloc.vec.Vec.index_mut (core.slice.index.SliceIndexUsizeSlice Bool) fv v
                      let (_, index_mut_back1) ← alloc.vec.Vec.index_mut (core.slice.index.SliceIndexUsizeSlice Std.Usize) fp v
                      let fq2 ← alloc.vec.Vec.push fq v
                      let b2 ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) bwd_vis v
                      let (v1, v2, i1) ←
                        if b2 then ok (index_mut_back true, index_mut_back1 u, v)
                        else ok (index_mut_back true, index_mut_back1 u, n)
                      ok (v1, v2, fq2, i1)
                  else ok (fv, fp, fq, n)
                else ok (fv, fp, fq, n)) ⦃ st =>
              BidisSideInv live st.1 st.2.1 st.2.2.1 ∧
              st.2.2.2.val ≤ n.val ∧
              prefixLen ≤ st.2.2.1.val.length ∧
              st.2.2.1.val.take prefixLen = fwd_queue.val.take prefixLen ∧
              (let c0 := bidisEdgesOnlyCsr edges live
               let g0 := c0.toGraph
               let mCur : Option Nat := if st.2.2.2.val = n.val then none else some st.2.2.2.val
               let rNext := bidisScanNeighbors g0
                 (sliceList c0.edges (i.val + 1) (min end_e.val edges.val.length))
                 (visitedFn st.1) (visitedFn bwd_vis) (parentFn st.2.1 n.val) u.val
                 ((st.2.2.1.val.drop prefixLen).map (·.val)) mCur
               let rPrev := bidisScanNeighbors g0
                 (sliceList c0.edges i.val (min end_e.val edges.val.length))
                 (visitedFn fv) (visitedFn bwd_vis) (parentFn fp n.val) u.val
                 ((fq.val.drop prefixLen).map (·.val)) none
               (∀ x, rNext.1 x = rPrev.1 x) ∧
               (∀ x, rNext.2.1 x = rPrev.2.1 x) ∧
               rNext.2.2.1 = rPrev.2.2.1 ∧
               rNext.2.2.2 = rPrev.2.2.2) ⦄ := by
            by_cases hvn : v < n
            · simp only [hvn, ↓reduceIte]
              have hv_n : v.val < n.val := hvn
              have hv_live : v.val < live.val.length := by omega
              apply WP.spec_bind (Slice.index_usize_spec live v hv_live)
              intro b hb
              by_cases hbt : b = true
              · simp only [hbt, ↓reduceIte, alloc.vec.Vec.index_slice_index]
                have hv_fv : v.val < fv.length := by
                  change v.val < fv.val.length
                  rw [hcur_side.vis_len]; exact hv_live
                apply WP.spec_bind (alloc.vec.Vec.index_usize_spec fv v hv_fv)
                intro b1 hb1
                have hv_fv_val : v.val < fv.val.length := hv_fv
                by_cases hb1t : b1 = true
                · simp only [hb1t, ↓reduceIte, WP.spec_ok]
                  refine ⟨hcur_side, le_rfl, hcur_pref, hcur_take, ?_⟩
                  rw [hslice, ← hv]
                  have hglive : (bidisEdgesOnlyCsr edges live).toGraph.live v.val = true := by
                    simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_live, ← hb, hbt]
                  have hvis_v : visitedFn fv v.val = true := by
                    simp only [visitedFn, hv_fv_val, ↓reduceDIte]
                    rw [← hb1, hb1t]
                  simp only [bidisScanNeighbors, hglive, hvis_v, Bool.not_true,
                    Bool.and_false, Bool.false_eq_true, ↓reduceIte]
                  exact ⟨fun _ => trivial, fun _ => trivial, trivial, trivial⟩
                · have hb1f : b1 = false := Bool.eq_false_iff.mpr hb1t
                  simp only [hb1f, Bool.false_eq_true, ↓reduceIte, alloc.vec.Vec.index_mut_slice_index]
                  apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec fv v hv_fv)
                  rintro ⟨_, back_fv⟩ ⟨_, hback_fv⟩
                  have hv_fp : v.val < fp.length := by
                    change v.val < fp.val.length
                    rw [hcur_side.par_len]; exact hv_live
                  have hv_fp_val : v.val < fp.val.length := hv_fp
                  apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec fp v hv_fp)
                  rintro ⟨_, back_fp⟩ ⟨_, hback_fp⟩
                  have hq_lt_max : fq.val.length < Usize.max := by
                    have hct := countTrue_set_true_of_false fv.val v.val hv_fv_val (by rw [← hb1, hb1f])
                    have hle := countTrue_le_length (fv.val.set v.val true)
                    simp only [List.length_set] at hle
                    have hlive_max : live.val.length ≤ Usize.max := live.property
                    have hvis_l : fv.val.length = live.val.length := hcur_side.vis_len
                    have hq_c : fq.val.length = countTrue fv.val := hcur_side.q_count
                    omega
                  apply WP.spec_bind (alloc.vec.Vec.push_spec fq v hq_lt_max)
                  intro fq2 hfq2
                  have hv_bwd : v.val < bwd_vis.length := by
                    change v.val < bwd_vis.val.length
                    rw [hbwd_len]; exact hv_live
                  have hv_bwd_val : v.val < bwd_vis.val.length := hv_bwd
                  apply WP.spec_bind (alloc.vec.Vec.index_usize_spec bwd_vis v hv_bwd)
                  intro b2 hb2
                  have hfv_set : (back_fv true).val = fv.val.set v.val true := by
                    rw [hback_fv, alloc.vec.Vec.set_val_eq]
                  have hfp_set : (back_fp u).val = fp.val.set v.val u := by
                    rw [hback_fp, alloc.vec.Vec.set_val_eq]
                  have hfv_len : (back_fv true).val.length = live.val.length := by
                    rw [hfv_set, List.length_set, hcur_side.vis_len]
                  have hfp_len : (back_fp u).val.length = live.val.length := by
                    rw [hfp_set, List.length_set, hcur_side.par_len]
                  have hfq2_val : fq2.val = fq.val ++ [v] := hfq2
                  have hfq2_count : fq2.val.length = countTrue (back_fv true).val := by
                    rw [hfq2_val, List.length_append, List.length_singleton, hfv_set,
                      countTrue_set_true_of_false fv.val v.val hv_fv_val (by rw [← hb1, hb1f]),
                      hcur_side.q_count]
                  have hfq2_lt : ∀ w ∈ fq2.val, w.val < live.val.length := by
                    intro w hw
                    rw [hfq2_val, List.mem_append, List.mem_singleton] at hw
                    rcases hw with hw | rfl
                    · exact hcur_side.q_lt w hw
                    · exact hv_live
                  have hside2 : BidisSideInv live (back_fv true) (back_fp u) fq2 :=
                    ⟨hfv_len, hfp_len, hfq2_count, hfq2_lt⟩
                  have hpref2 : prefixLen ≤ fq2.val.length := by
                    rw [hfq2_val, List.length_append]; omega
                  have htake2 : fq2.val.take prefixLen = fwd_queue.val.take prefixLen := by
                    rw [hfq2_val, List.take_append_of_le_length hcur_pref, hcur_take]
                  have hdrop2 : (fq2.val.drop prefixLen).map (·.val) =
                      (fq.val.drop prefixLen).map (·.val) ++ [v.val] := by
                    rw [hfq2_val, List.drop_append_of_le_length hcur_pref, List.map_append, List.map_singleton]
                  have hvis2 : ∀ x, visitedFn (back_fv true) x =
                      if x = v.val then true else visitedFn fv x := by
                    intro x; rw [hback_fv]; exact visitedFn_set_eq hv_fv_val x
                  have hpar2 : ∀ x, parentFn (back_fp u) n.val x =
                      if x = v.val then u.val else parentFn fp n.val x := by
                    intro x; rw [hback_fp]; exact parentFn_set_eq hv_fp_val x
                  have hglive : (bidisEdgesOnlyCsr edges live).toGraph.live v.val = true := by
                    simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_live, ← hb, hbt]
                  have hvis_v : visitedFn fv v.val = false := by
                    unfold visitedFn
                    simp only [hv_fv_val, ↓reduceDIte]
                    exact hb1.symm.trans hb1f
                  have hbwd_v : visitedFn bwd_vis v.val = b2 := by
                    simp [visitedFn, hv_bwd_val, ← hb2]
                  by_cases hb2t : b2 = true
                  · simp only [hb2t, ↓reduceIte]
                    apply WP.spec_bind (Pₘ := fun r => r = (back_fv true, back_fp u, v))
                    · rw [WP.spec_ok]
                    · rintro ⟨v1, v2, i1⟩ heq
                      cases heq
                      change ok (back_fv true, back_fp u, fq2, v) ⦃ _ ⦄
                      rw [WP.spec_ok]
                      dsimp only
                      refine ⟨hside2, by omega, hpref2, htake2, ?_⟩
                      have hvm_ne : v.val ≠ n.val := by omega
                      simp only [hvm_ne, ↓reduceIte]
                      rw [hslice, ← hv]
                      simp only [bidisScanNeighbors, hglive, hvis_v, Bool.not_false, Bool.and_self,
                        ↓reduceIte, hbwd_v, hb2t]
                      cases sliceList (bidisEdgesOnlyCsr edges live).edges (i.val + 1)
                          (min end_e.val edges.val.length) with
                      | nil =>
                          exact ⟨hvis2, hpar2, hdrop2, trivial⟩
                      | cons _ _ =>
                          exact ⟨hvis2, hpar2, hdrop2, trivial⟩
                  · have hb2f : b2 = false := Bool.eq_false_iff.mpr hb2t
                    simp only [hb2f, Bool.false_eq_true, ↓reduceIte]
                    apply WP.spec_bind (Pₘ := fun r => r = (back_fv true, back_fp u, n))
                    · rw [WP.spec_ok]
                    · rintro ⟨v1, v2, i1⟩ heq
                      cases heq
                      change ok (back_fv true, back_fp u, fq2, n) ⦃ _ ⦄
                      rw [WP.spec_ok]
                      dsimp only
                      refine ⟨hside2, le_rfl, hpref2, htake2, ?_⟩
                      rw [hslice, ← hv]
                      simp only [bidisScanNeighbors, hglive, hvis_v, Bool.not_false, Bool.and_self,
                        ↓reduceIte, hbwd_v, hb2f, Bool.false_eq_true]
                      have hvis_fun : visitedFn (back_fv true) =
                          fun x => if x = v.val then true else visitedFn fv x := funext hvis2
                      have hpar_fun : parentFn (back_fp u) n.val =
                          fun x => if x = v.val then u.val else parentFn fp n.val x := funext hpar2
                      rw [hvis_fun, hpar_fun, hdrop2]
                      exact ⟨fun _ => rfl, fun _ => rfl, rfl, rfl⟩
              · have hbf : b = false := Bool.eq_false_iff.mpr hbt
                simp only [hbf, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
                refine ⟨hcur_side, le_rfl, hcur_pref, hcur_take, ?_⟩
                rw [hslice, ← hv]
                have hglive : (bidisEdgesOnlyCsr edges live).toGraph.live v.val = false := by
                  simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_live, ← hb, hbf]
                simp only [bidisScanNeighbors, hglive, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
                exact ⟨fun _ => trivial, fun _ => trivial, trivial, trivial⟩
            · simp only [hvn, ↓reduceIte, WP.spec_ok]
              refine ⟨hcur_side, le_rfl, hcur_pref, hcur_take, ?_⟩
              rw [hslice, ← hv]
              have hv_n : ¬ v.val < n.val := hvn
              have hv_ge : live.val.length ≤ v.val := by omega
              have hglive : (bidisEdgesOnlyCsr edges live).toGraph.live v.val = false := by
                simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_ge]
              simp only [bidisScanNeighbors, hglive, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
              exact ⟨fun _ => trivial, fun _ => trivial, trivial, trivial⟩
          apply WP.spec_bind hstep
          rintro ⟨fv1, fp1, fq1, m1⟩ ⟨h1_side, h1_mle, h1_pref, h1_take, h1_eq⟩
          have hi1_bnd : i.val + 1 ≤ Usize.max := by
            have := edges.property; omega
          have hadd : i + 1#usize ⦃ i1 => i1.val = i.val + 1 ⦄ := by
            step; omega
          apply WP.spec_bind hadd
          intro idx1 hidx1
          simp only [WP.spec_ok]
          dsimp only at h1_eq hcur_eq ⊢
          have hmeas : measure (fv1, fp1, fq1, m1, idx1) < measure (fv, fp, fq, m, i) := by
            simp only [measure, hidx1]; omega
          refine ⟨⟨h1_side, h1_mle, h1_pref, h1_take, fun hlt => by
            have heqm := (hcur_lt hlt).2.2.2
            have heqn : n.val = meet.val := by rw [← hm_eq, heqm]
            omega, ?_⟩, hmeas⟩
          rw [hidx1]
          have hm_val : (if m.val = n.val then none else some m.val) = none := by simp [hm_eq]
          rw [hm_val] at hcur_eq
          exact ⟨fun x => (h1_eq.1 x).trans (hcur_eq.1 x),
                 fun x => (h1_eq.2.1 x).trans (hcur_eq.2.1 x),
                 h1_eq.2.2.1.trans hcur_eq.2.2.1,
                 h1_eq.2.2.2.trans hcur_eq.2.2.2⟩
        · simp only [hi_edges, ↓reduceIte, WP.spec_ok]
          have himin : min end_e.val edges.val.length ≤ i.val := by scalar_tac
          have hempty : sliceList (bidisEdgesOnlyCsr edges live).edges i.val
              (min end_e.val edges.val.length) = [] := by
            have heq := sliceList_empty_of_le (xs := (bidisEdgesOnlyCsr edges live).edges) himin
            simpa [bidisEdgesOnlyCsr] using heq
          dsimp only at hcur_eq ⊢
          rw [hempty] at hcur_eq
          have hm_val : (if m.val = n.val then none else some m.val) = none := by simp [hm_eq]
          rw [hm_val] at hcur_eq
          simp only [bidisScanNeighbors] at hcur_eq
          exact ⟨hcur_side, le_rfl, hcur_pref, hcur_take, fun hlt => by
            have heqm := (hcur_lt hlt).2.2.2
            have heqn : n.val = meet.val := by rw [← hm_eq, heqm]
            omega,
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
      · simp only [hi_end, ↓reduceIte, WP.spec_ok]
        have himin : min end_e.val edges.val.length ≤ i.val := by scalar_tac
        have hempty : sliceList (bidisEdgesOnlyCsr edges live).edges i.val
            (min end_e.val edges.val.length) = [] := by
          have heq := sliceList_empty_of_le (xs := (bidisEdgesOnlyCsr edges live).edges) himin
          simpa [bidisEdgesOnlyCsr] using heq
        dsimp only at hcur_eq ⊢
        rw [hempty] at hcur_eq
        have hm_val : (if m.val = n.val then none else some m.val) = none := by simp [hm_eq]
        rw [hm_val] at hcur_eq
        simp only [bidisScanNeighbors] at hcur_eq
        exact ⟨hcur_side, le_rfl, hcur_pref, hcur_take, fun hlt => by
            have heqm := (hcur_lt hlt).2.2.2
            have heqn : n.val = meet.val := by rw [← hm_eq, heqm]
            omega,
          fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
          hcur_eq.2.2.1, hcur_eq.2.2.2⟩
    · simp only [hm_eq, ↓reduceIte, WP.spec_ok]
      have hm_ne : m.val ≠ n.val := fun h => hm_eq (UScalar.eq_of_val_eq h)
      dsimp only at hcur_eq ⊢
      simp only [hm_ne, ↓reduceIte] at hcur_eq ⊢
      cases hnbrs : sliceList (bidisEdgesOnlyCsr edges live).edges i.val
          (min end_e.val edges.val.length) with
      | nil =>
          rw [hnbrs] at hcur_eq
          simp only [bidisScanNeighbors] at hcur_eq
          refine ⟨hcur_side, hm_le, hcur_pref, hcur_take, fun hlt => ?_,
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
          rcases hcur_lt hlt with ⟨rfl, rfl, rfl, rfl⟩; rfl
      | cons _ _ =>
          rw [hnbrs] at hcur_eq
          simp only [bidisScanNeighbors] at hcur_eq
          refine ⟨hcur_side, hm_le, hcur_pref, hcur_take, fun hlt => ?_,
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
          rcases hcur_lt hlt with ⟨rfl, rfl, rfl, rfl⟩; rfl
  · refine ⟨hside, hmeet_le, hprefix, rfl, fun _ => ⟨rfl, rfl, rfl, rfl⟩,
      fun _ => rfl, fun _ => rfl, rfl, rfl⟩

private theorem bidis_scan_bwd_spec
    (rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (fwd_vis : alloc.vec.Vec Bool) (u end_e : Std.Usize)
    (bwd_vis : alloc.vec.Vec Bool) (bwd_parent : alloc.vec.Vec Std.Usize)
    (bwd_queue : alloc.vec.Vec Std.Usize) (meet idx : Std.Usize)
    (prefixLen : Nat)
    (hn : n.val = live.val.length)
    (hfwd_len : fwd_vis.val.length = live.val.length)
    (_hu_n : u.val < live.val.length)
    (hmeet_le : meet.val ≤ n.val)
    (hside : BidisSideInv live bwd_vis bwd_parent bwd_queue)
    (hprefix : prefixLen ≤ bwd_queue.val.length) :
    bidis_csr_loop0_loop1_loop0 rev_edges live n fwd_vis bwd_vis bwd_parent bwd_queue meet u idx end_e ⦃ res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.val ≤ n.val ∧
      prefixLen ≤ res.2.2.1.val.length ∧
      res.2.2.1.val.take prefixLen = bwd_queue.val.take prefixLen ∧
      (meet.val < n.val → res = (bwd_vis, bwd_parent, bwd_queue, meet)) ∧
      (let c0 := bidisEdgesOnlyCsr rev_edges live
       let g0 := c0.toGraph
       let nbrs := sliceList c0.edges idx.val (min end_e.val rev_edges.val.length)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.val = n.val then none else some res.2.2.2.val
       let r := bidisScanNeighbors g0 nbrs (visitedFn bwd_vis) (visitedFn fwd_vis)
                  (parentFn bwd_parent n.val) u.val
                  ((bwd_queue.val.drop prefixLen).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop prefixLen).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2) ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Prop :=
    fun (bv, bp, bq, m, i) =>
      BidisSideInv live bv bp bq ∧
      m.val ≤ n.val ∧
      prefixLen ≤ bq.val.length ∧
      bq.val.take prefixLen = bwd_queue.val.take prefixLen ∧
      (meet.val < n.val → bv = bwd_vis ∧ bp = bwd_parent ∧ bq = bwd_queue ∧ m = meet) ∧
      (let c0 := bidisEdgesOnlyCsr rev_edges live
       let g0 := c0.toGraph
       let nbrs := sliceList c0.edges i.val (min end_e.val rev_edges.val.length)
       let mCur : Option Nat := if m.val = n.val then none else some m.val
       let r := bidisScanNeighbors g0 nbrs (visitedFn bv) (visitedFn fwd_vis)
                  (parentFn bp n.val) u.val ((bq.val.drop prefixLen).map (·.val)) mCur
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let r0 := bidisScanNeighbors g0 (sliceList c0.edges idx.val (min end_e.val rev_edges.val.length))
                   (visitedFn bwd_vis) (visitedFn fwd_vis) (parentFn bwd_parent n.val) u.val
                   ((bwd_queue.val.drop prefixLen).map (·.val)) m0
       (∀ x, r.1 x = r0.1 x) ∧
       (∀ x, r.2.1 x = r0.2.1 x) ∧
       r.2.2.1 = r0.2.2.1 ∧
       r.2.2.2 = r0.2.2.2)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, _, i) => min end_e.val rev_edges.val.length - i.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.val ≤ n.val ∧
      prefixLen ≤ res.2.2.1.val.length ∧
      res.2.2.1.val.take prefixLen = bwd_queue.val.take prefixLen ∧
      (meet.val < n.val → res = (bwd_vis, bwd_parent, bwd_queue, meet)) ∧
      (let c0 := bidisEdgesOnlyCsr rev_edges live
       let g0 := c0.toGraph
       let nbrs := sliceList c0.edges idx.val (min end_e.val rev_edges.val.length)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.val = n.val then none else some res.2.2.2.val
       let r := bidisScanNeighbors g0 nbrs (visitedFn bwd_vis) (visitedFn fwd_vis)
                  (parentFn bwd_parent n.val) u.val
                  ((bwd_queue.val.drop prefixLen).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop prefixLen).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2))
    (fun (bv, bp, bq, m, i) =>
      bidis_csr_loop0_loop1_loop0.body rev_edges live n fwd_vis u end_e bv bp bq m i)
    (bwd_vis, bwd_parent, bwd_queue, meet, idx)
  apply hloop
  · rintro ⟨bv, bp, bq, m, i⟩ ⟨hcur_side, hm_le, hcur_pref, hcur_take, hcur_lt, hcur_eq⟩
    unfold bidis_csr_loop0_loop1_loop0.body
    by_cases hm_eq : m = n
    · simp only [hm_eq, ↓reduceIte]
      by_cases hi_end : i < end_e
      · simp only [hi_end, ↓reduceIte]
        by_cases hi_edges : i < rev_edges.len
        · simp only [hi_edges, ↓reduceIte]
          have hi_lt : i.val < rev_edges.val.length := by scalar_tac
          have hi_lt_min : i.val < min end_e.val rev_edges.val.length := by scalar_tac
          have hslice : sliceList (bidisEdgesOnlyCsr rev_edges live).edges i.val
              (min end_e.val rev_edges.val.length) =
              (rev_edges.val[i.val]).val :: sliceList (bidisEdgesOnlyCsr rev_edges live).edges (i.val + 1)
                (min end_e.val rev_edges.val.length) := by
            have hsz : i.val < (bidisEdgesOnlyCsr rev_edges live).edges.size := by
              simp [bidisEdgesOnlyCsr, hi_lt]
            have heq := sliceList_succ_of_lt hi_lt_min hsz
            simpa [bidisEdgesOnlyCsr, hi_lt] using heq
          apply WP.spec_bind (Slice.index_usize_spec rev_edges i hi_lt)
          intro v hv
          have hstep :
              (if v < n then do
                  let b ← Slice.index_usize live v
                  if b then
                    let b1 ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) bv v
                    if b1 then ok (bv, bp, bq, n)
                    else
                      let (_, index_mut_back) ← alloc.vec.Vec.index_mut (core.slice.index.SliceIndexUsizeSlice Bool) bv v
                      let (_, index_mut_back1) ← alloc.vec.Vec.index_mut (core.slice.index.SliceIndexUsizeSlice Std.Usize) bp v
                      let bq2 ← alloc.vec.Vec.push bq v
                      let b2 ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) fwd_vis v
                      let (v1, v2, i1) ←
                        if b2 then ok (index_mut_back true, index_mut_back1 u, v)
                        else ok (index_mut_back true, index_mut_back1 u, n)
                      ok (v1, v2, bq2, i1)
                  else ok (bv, bp, bq, n)
                else ok (bv, bp, bq, n)) ⦃ st =>
              BidisSideInv live st.1 st.2.1 st.2.2.1 ∧
              st.2.2.2.val ≤ n.val ∧
              prefixLen ≤ st.2.2.1.val.length ∧
              st.2.2.1.val.take prefixLen = bwd_queue.val.take prefixLen ∧
              (let c0 := bidisEdgesOnlyCsr rev_edges live
               let g0 := c0.toGraph
               let mCur : Option Nat := if st.2.2.2.val = n.val then none else some st.2.2.2.val
               let rNext := bidisScanNeighbors g0
                 (sliceList c0.edges (i.val + 1) (min end_e.val rev_edges.val.length))
                 (visitedFn st.1) (visitedFn fwd_vis) (parentFn st.2.1 n.val) u.val
                 ((st.2.2.1.val.drop prefixLen).map (·.val)) mCur
               let rPrev := bidisScanNeighbors g0
                 (sliceList c0.edges i.val (min end_e.val rev_edges.val.length))
                 (visitedFn bv) (visitedFn fwd_vis) (parentFn bp n.val) u.val
                 ((bq.val.drop prefixLen).map (·.val)) none
               (∀ x, rNext.1 x = rPrev.1 x) ∧
               (∀ x, rNext.2.1 x = rPrev.2.1 x) ∧
               rNext.2.2.1 = rPrev.2.2.1 ∧
               rNext.2.2.2 = rPrev.2.2.2) ⦄ := by
            by_cases hvn : v < n
            · simp only [hvn, ↓reduceIte]
              have hv_n : v.val < n.val := hvn
              have hv_live : v.val < live.val.length := by omega
              apply WP.spec_bind (Slice.index_usize_spec live v hv_live)
              intro b hb
              by_cases hbt : b = true
              · simp only [hbt, ↓reduceIte, alloc.vec.Vec.index_slice_index]
                have hv_bv : v.val < bv.length := by
                  change v.val < bv.val.length
                  rw [hcur_side.vis_len]; exact hv_live
                apply WP.spec_bind (alloc.vec.Vec.index_usize_spec bv v hv_bv)
                intro b1 hb1
                have hv_bv_val : v.val < bv.val.length := hv_bv
                by_cases hb1t : b1 = true
                · simp only [hb1t, ↓reduceIte, WP.spec_ok]
                  refine ⟨hcur_side, le_rfl, hcur_pref, hcur_take, ?_⟩
                  rw [hslice, ← hv]
                  have hglive : (bidisEdgesOnlyCsr rev_edges live).toGraph.live v.val = true := by
                    simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_live, ← hb, hbt]
                  have hvis_v : visitedFn bv v.val = true := by
                    simp only [visitedFn, hv_bv_val, ↓reduceDIte]
                    rw [← hb1, hb1t]
                  simp only [bidisScanNeighbors, hglive, hvis_v, Bool.not_true,
                    Bool.and_false, Bool.false_eq_true, ↓reduceIte]
                  exact ⟨fun _ => trivial, fun _ => trivial, trivial, trivial⟩
                · have hb1f : b1 = false := Bool.eq_false_iff.mpr hb1t
                  simp only [hb1f, Bool.false_eq_true, ↓reduceIte, alloc.vec.Vec.index_mut_slice_index]
                  apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec bv v hv_bv)
                  rintro ⟨_, back_bv⟩ ⟨_, hback_bv⟩
                  have hv_bp : v.val < bp.length := by
                    change v.val < bp.val.length
                    rw [hcur_side.par_len]; exact hv_live
                  have hv_bp_val : v.val < bp.val.length := hv_bp
                  apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec bp v hv_bp)
                  rintro ⟨_, back_bp⟩ ⟨_, hback_bp⟩
                  have hq_lt_max : bq.val.length < Usize.max := by
                    have hct := countTrue_set_true_of_false bv.val v.val hv_bv_val (by rw [← hb1, hb1f])
                    have hle := countTrue_le_length (bv.val.set v.val true)
                    simp only [List.length_set] at hle
                    have hlive_max : live.val.length ≤ Usize.max := live.property
                    have hvis_l : bv.val.length = live.val.length := hcur_side.vis_len
                    have hq_c : bq.val.length = countTrue bv.val := hcur_side.q_count
                    omega
                  apply WP.spec_bind (alloc.vec.Vec.push_spec bq v hq_lt_max)
                  intro bq2 hbq2
                  have hv_fwd : v.val < fwd_vis.length := by
                    change v.val < fwd_vis.val.length
                    rw [hfwd_len]; exact hv_live
                  have hv_fwd_val : v.val < fwd_vis.val.length := hv_fwd
                  apply WP.spec_bind (alloc.vec.Vec.index_usize_spec fwd_vis v hv_fwd)
                  intro b2 hb2
                  have hbv_set : (back_bv true).val = bv.val.set v.val true := by
                    rw [hback_bv, alloc.vec.Vec.set_val_eq]
                  have hbp_set : (back_bp u).val = bp.val.set v.val u := by
                    rw [hback_bp, alloc.vec.Vec.set_val_eq]
                  have hbv_len : (back_bv true).val.length = live.val.length := by
                    rw [hbv_set, List.length_set, hcur_side.vis_len]
                  have hbp_len : (back_bp u).val.length = live.val.length := by
                    rw [hbp_set, List.length_set, hcur_side.par_len]
                  have hbq2_val : bq2.val = bq.val ++ [v] := hbq2
                  have hbq2_count : bq2.val.length = countTrue (back_bv true).val := by
                    rw [hbq2_val, List.length_append, List.length_singleton, hbv_set,
                      countTrue_set_true_of_false bv.val v.val hv_bv_val (by rw [← hb1, hb1f]),
                      hcur_side.q_count]
                  have hbq2_lt : ∀ w ∈ bq2.val, w.val < live.val.length := by
                    intro w hw
                    rw [hbq2_val, List.mem_append, List.mem_singleton] at hw
                    rcases hw with hw | rfl
                    · exact hcur_side.q_lt w hw
                    · exact hv_live
                  have hside2 : BidisSideInv live (back_bv true) (back_bp u) bq2 :=
                    ⟨hbv_len, hbp_len, hbq2_count, hbq2_lt⟩
                  have hpref2 : prefixLen ≤ bq2.val.length := by
                    rw [hbq2_val, List.length_append]; omega
                  have htake2 : bq2.val.take prefixLen = bwd_queue.val.take prefixLen := by
                    rw [hbq2_val, List.take_append_of_le_length hcur_pref, hcur_take]
                  have hdrop2 : (bq2.val.drop prefixLen).map (·.val) =
                      (bq.val.drop prefixLen).map (·.val) ++ [v.val] := by
                    rw [hbq2_val, List.drop_append_of_le_length hcur_pref, List.map_append, List.map_singleton]
                  have hvis2 : ∀ x, visitedFn (back_bv true) x =
                      if x = v.val then true else visitedFn bv x := by
                    intro x; rw [hback_bv]; exact visitedFn_set_eq hv_bv_val x
                  have hpar2 : ∀ x, parentFn (back_bp u) n.val x =
                      if x = v.val then u.val else parentFn bp n.val x := by
                    intro x; rw [hback_bp]; exact parentFn_set_eq hv_bp_val x
                  have hglive : (bidisEdgesOnlyCsr rev_edges live).toGraph.live v.val = true := by
                    simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_live, ← hb, hbt]
                  have hvis_v : visitedFn bv v.val = false := by
                    unfold visitedFn
                    simp only [hv_bv_val, ↓reduceDIte]
                    exact hb1.symm.trans hb1f
                  have hfwd_v : visitedFn fwd_vis v.val = b2 := by
                    simp [visitedFn, hv_fwd_val, ← hb2]
                  by_cases hb2t : b2 = true
                  · simp only [hb2t, ↓reduceIte]
                    apply WP.spec_bind (Pₘ := fun r => r = (back_bv true, back_bp u, v))
                    · rw [WP.spec_ok]
                    · rintro ⟨v1, v2, i1⟩ heq
                      cases heq
                      change ok (back_bv true, back_bp u, bq2, v) ⦃ _ ⦄
                      rw [WP.spec_ok]
                      dsimp only
                      refine ⟨hside2, by omega, hpref2, htake2, ?_⟩
                      have hvm_ne : v.val ≠ n.val := by omega
                      simp only [hvm_ne, ↓reduceIte]
                      rw [hslice, ← hv]
                      simp only [bidisScanNeighbors, hglive, hvis_v, Bool.not_false, Bool.and_self,
                        ↓reduceIte, hfwd_v, hb2t]
                      cases sliceList (bidisEdgesOnlyCsr rev_edges live).edges (i.val + 1)
                          (min end_e.val rev_edges.val.length) with
                      | nil =>
                          exact ⟨hvis2, hpar2, hdrop2, trivial⟩
                      | cons _ _ =>
                          exact ⟨hvis2, hpar2, hdrop2, trivial⟩
                  · have hb2f : b2 = false := Bool.eq_false_iff.mpr hb2t
                    simp only [hb2f, Bool.false_eq_true, ↓reduceIte]
                    apply WP.spec_bind (Pₘ := fun r => r = (back_bv true, back_bp u, n))
                    · rw [WP.spec_ok]
                    · rintro ⟨v1, v2, i1⟩ heq
                      cases heq
                      change ok (back_bv true, back_bp u, bq2, n) ⦃ _ ⦄
                      rw [WP.spec_ok]
                      dsimp only
                      refine ⟨hside2, le_rfl, hpref2, htake2, ?_⟩
                      rw [hslice, ← hv]
                      simp only [bidisScanNeighbors, hglive, hvis_v,
                        Bool.not_false, Bool.and_self, ↓reduceIte, hfwd_v, hb2f, Bool.false_eq_true]
                      have hvis_fun : visitedFn (back_bv true) =
                          fun x => if x = v.val then true else visitedFn bv x := funext hvis2
                      have hpar_fun : parentFn (back_bp u) n.val =
                          fun x => if x = v.val then u.val else parentFn bp n.val x := funext hpar2
                      rw [hvis_fun, hpar_fun, hdrop2]
                      exact ⟨fun _ => rfl, fun _ => rfl, rfl, rfl⟩
              · have hbf : b = false := Bool.eq_false_iff.mpr hbt
                simp only [hbf, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
                refine ⟨hcur_side, le_rfl, hcur_pref, hcur_take, ?_⟩
                rw [hslice, ← hv]
                have hglive : (bidisEdgesOnlyCsr rev_edges live).toGraph.live v.val = false := by
                  simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_live, ← hb, hbf]
                simp only [bidisScanNeighbors, hglive, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
                exact ⟨fun _ => trivial, fun _ => trivial, trivial, trivial⟩
            · simp only [hvn, ↓reduceIte, WP.spec_ok]
              refine ⟨hcur_side, le_rfl, hcur_pref, hcur_take, ?_⟩
              rw [hslice, ← hv]
              have hv_n : ¬ v.val < n.val := hvn
              have hv_ge : live.val.length ≤ v.val := by omega
              have hglive : (bidisEdgesOnlyCsr rev_edges live).toGraph.live v.val = false := by
                simp [CsrGraph.toGraph, CsrGraph.liveFn, bidisEdgesOnlyCsr, hv_ge]
              simp only [bidisScanNeighbors, hglive, Bool.false_and, Bool.false_eq_true, ↓reduceIte]
              exact ⟨fun _ => trivial, fun _ => trivial, trivial, trivial⟩
          apply WP.spec_bind hstep
          rintro ⟨bv1, bp1, bq1, m1⟩ ⟨h1_side, h1_mle, h1_pref, h1_take, h1_eq⟩
          have hi1_bnd : i.val + 1 ≤ Usize.max := by
            have := rev_edges.property; omega
          have hadd : i + 1#usize ⦃ i1 => i1.val = i.val + 1 ⦄ := by
            step; omega
          apply WP.spec_bind hadd
          intro idx1 hidx1
          simp only [WP.spec_ok]
          dsimp only at h1_eq hcur_eq ⊢
          have hmeas : measure (bv1, bp1, bq1, m1, idx1) < measure (bv, bp, bq, m, i) := by
            simp only [measure, hidx1]; omega
          refine ⟨⟨h1_side, h1_mle, h1_pref, h1_take, fun hlt => by
            have heqm := (hcur_lt hlt).2.2.2
            have heqn : n.val = meet.val := by rw [← hm_eq, heqm]
            omega, ?_⟩, hmeas⟩
          rw [hidx1]
          have hm_val : (if m.val = n.val then none else some m.val) = none := by simp [hm_eq]
          rw [hm_val] at hcur_eq
          exact ⟨fun x => (h1_eq.1 x).trans (hcur_eq.1 x),
                 fun x => (h1_eq.2.1 x).trans (hcur_eq.2.1 x),
                 h1_eq.2.2.1.trans hcur_eq.2.2.1,
                 h1_eq.2.2.2.trans hcur_eq.2.2.2⟩
        · simp only [hi_edges, ↓reduceIte, WP.spec_ok]
          have himin : min end_e.val rev_edges.val.length ≤ i.val := by scalar_tac
          have hempty : sliceList (bidisEdgesOnlyCsr rev_edges live).edges i.val
              (min end_e.val rev_edges.val.length) = [] := by
            have heq := sliceList_empty_of_le (xs := (bidisEdgesOnlyCsr rev_edges live).edges) himin
            simpa [bidisEdgesOnlyCsr] using heq
          dsimp only at hcur_eq ⊢
          rw [hempty] at hcur_eq
          have hm_val : (if m.val = n.val then none else some m.val) = none := by simp [hm_eq]
          rw [hm_val] at hcur_eq
          simp only [bidisScanNeighbors] at hcur_eq
          exact ⟨hcur_side, le_rfl, hcur_pref, hcur_take, fun hlt => by
            have heqm := (hcur_lt hlt).2.2.2
            have heqn : n.val = meet.val := by rw [← hm_eq, heqm]
            omega,
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
      · simp only [hi_end, ↓reduceIte, WP.spec_ok]
        have himin : min end_e.val rev_edges.val.length ≤ i.val := by scalar_tac
        have hempty : sliceList (bidisEdgesOnlyCsr rev_edges live).edges i.val
            (min end_e.val rev_edges.val.length) = [] := by
          have heq := sliceList_empty_of_le (xs := (bidisEdgesOnlyCsr rev_edges live).edges) himin
          simpa [bidisEdgesOnlyCsr] using heq
        dsimp only at hcur_eq ⊢
        rw [hempty] at hcur_eq
        have hm_val : (if m.val = n.val then none else some m.val) = none := by simp [hm_eq]
        rw [hm_val] at hcur_eq
        simp only [bidisScanNeighbors] at hcur_eq
        exact ⟨hcur_side, le_rfl, hcur_pref, hcur_take, fun hlt => by
            have heqm := (hcur_lt hlt).2.2.2
            have heqn : n.val = meet.val := by rw [← hm_eq, heqm]
            omega,
          fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
          hcur_eq.2.2.1, hcur_eq.2.2.2⟩
    · simp only [hm_eq, ↓reduceIte, WP.spec_ok]
      have hm_ne : m.val ≠ n.val := fun h => hm_eq (UScalar.eq_of_val_eq h)
      dsimp only at hcur_eq ⊢
      simp only [hm_ne, ↓reduceIte] at hcur_eq ⊢
      cases hnbrs : sliceList (bidisEdgesOnlyCsr rev_edges live).edges i.val
          (min end_e.val rev_edges.val.length) with
      | nil =>
          rw [hnbrs] at hcur_eq
          simp only [bidisScanNeighbors] at hcur_eq
          refine ⟨hcur_side, hm_le, hcur_pref, hcur_take, fun hlt => ?_,
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
          rcases hcur_lt hlt with ⟨rfl, rfl, rfl, rfl⟩; rfl
      | cons _ _ =>
          rw [hnbrs] at hcur_eq
          simp only [bidisScanNeighbors] at hcur_eq
          refine ⟨hcur_side, hm_le, hcur_pref, hcur_take, fun hlt => ?_,
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
          rcases hcur_lt hlt with ⟨rfl, rfl, rfl, rfl⟩; rfl
  · refine ⟨hside, hmeet_le, hprefix, rfl, fun _ => ⟨rfl, rfl, rfl, rfl⟩,
      fun _ => rfl, fun _ => rfl, rfl, rfl⟩

/-! ### Level Expansion Loops (`bidis_csr_loop0_loop0` and `bidis_csr_loop0_loop1`) -/

private theorem bidis_expand_fwd_spec
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (fwd_vis bwd_vis : alloc.vec.Vec Bool)
    (fwd_parent : alloc.vec.Vec Std.Usize) (fwd_queue : alloc.vec.Vec Std.Usize)
    (fwd_head meet fwd_end : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hbwd_len : bwd_vis.val.length = live.val.length)
    (hmeet_le : meet.val ≤ n.val)
    (hside : BidisSideInv live fwd_vis fwd_parent fwd_queue)
    (hhead_le : fwd_head.val ≤ fwd_end.val)
    (hend_le : fwd_end.val ≤ fwd_queue.val.length) :
    bidis_csr_loop0_loop0 offsets edges live n fwd_vis bwd_vis fwd_parent fwd_queue fwd_head meet fwd_end ⦃ res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.1.val ≤ fwd_end.val ∧
      fwd_end.val ≤ res.2.2.1.val.length ∧
      res.2.2.2.2.val ≤ n.val ∧
      (meet.val = n.val → fwd_head.val < fwd_end.val → fwd_head.val + 1 ≤ res.2.2.2.1.val) ∧
      (res.2.2.2.2.val = n.val → res.2.2.2.1 = fwd_end) ∧
      (let g := (slicesToCsr offsets edges live).toGraph
       let front := ((fwd_queue.val.take fwd_end.val).drop fwd_head.val).map (·.val)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.2.val = n.val then none else some res.2.2.2.2.val
       let r := bidisExpandLevel g front (visitedFn fwd_vis) (visitedFn bwd_vis)
                  (parentFn fwd_parent n.val) ((fwd_queue.val.drop fwd_end.val).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop fwd_end.val).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2) ⦄ := by
  let g := (slicesToCsr offsets edges live).toGraph
  have _ := hoff
  have hoff_sz : offsets.val.length = live.val.length + 1 := by
    simpa [slicesToCsr] using hc.1
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Prop :=
    fun (fv, fp, fq, fh, m) =>
      BidisSideInv live fv fp fq ∧
      fwd_head.val ≤ fh.val ∧
      fh.val ≤ fwd_end.val ∧
      fwd_end.val ≤ fq.val.length ∧
      fq.val.take fwd_end.val = fwd_queue.val.take fwd_end.val ∧
      m.val ≤ n.val ∧
      (meet.val = n.val → fwd_head.val < fwd_end.val →
        (fh.val = fwd_head.val ∨ fwd_head.val + 1 ≤ fh.val)) ∧
      (m.val < n.val → meet.val = n.val → fwd_head.val + 1 ≤ fh.val) ∧
      (let mCur : Option Nat := if m.val = n.val then none else some m.val
       let r := bidisExpandLevel g ((fq.val.take fwd_end.val).drop fh.val |>.map (·.val))
                  (visitedFn fv) (visitedFn bwd_vis) (parentFn fp n.val)
                  ((fq.val.drop fwd_end.val).map (·.val)) mCur
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let r0 := bidisExpandLevel g ((fwd_queue.val.take fwd_end.val).drop fwd_head.val |>.map (·.val))
                   (visitedFn fwd_vis) (visitedFn bwd_vis) (parentFn fwd_parent n.val)
                   ((fwd_queue.val.drop fwd_end.val).map (·.val)) m0
       (∀ x, r.1 x = r0.1 x) ∧
       (∀ x, r.2.1 x = r0.2.1 x) ∧
       r.2.2.1 = r0.2.2.1 ∧
       r.2.2.2 = r0.2.2.2)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, fh, _) => fwd_end.val - fh.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.1.val ≤ fwd_end.val ∧
      fwd_end.val ≤ res.2.2.1.val.length ∧
      res.2.2.2.2.val ≤ n.val ∧
      (meet.val = n.val → fwd_head.val < fwd_end.val → fwd_head.val + 1 ≤ res.2.2.2.1.val) ∧
      (res.2.2.2.2.val = n.val → res.2.2.2.1 = fwd_end) ∧
      (let front := ((fwd_queue.val.take fwd_end.val).drop fwd_head.val).map (·.val)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.2.val = n.val then none else some res.2.2.2.2.val
       let r := bidisExpandLevel g front (visitedFn fwd_vis) (visitedFn bwd_vis)
                  (parentFn fwd_parent n.val) ((fwd_queue.val.drop fwd_end.val).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop fwd_end.val).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2))
    (fun (fv, fp, fq, fh, m) =>
      bidis_csr_loop0_loop0.body offsets edges live n bwd_vis fwd_end fv fp fq fh m)
    (fwd_vis, fwd_parent, fwd_queue, fwd_head, meet)
  apply hloop
  · rintro ⟨fv, fp, fq, fh, m⟩ ⟨hcur_side, hfh_ge, hfh_le, hend_le_fq, hcur_take, hm_le, hcur_lt, hfh_gt, hcur_eq⟩
    unfold bidis_csr_loop0_loop0.body
    by_cases hm_eq : m = n
    · simp only [hm_eq, ↓reduceIte]
      by_cases hfh_lt : fh < fwd_end
      · simp only [hfh_lt, ↓reduceIte, alloc.vec.Vec.index_slice_index]
        have hfh_lt_val : fh.val < fwd_end.val := hfh_lt
        have hfh_lt_fq : fh.val < fq.length := by
          change fh.val < fq.val.length; omega
        have hfh_lt_fq_val : fh.val < fq.val.length := hfh_lt_fq
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec fq fh hfh_lt_fq)
        intro u hu
        have hfh1_max : fh.val + 1 ≤ Usize.max := by
          have := live.property
          have := hcur_side.q_le
          omega
        have hadd_fh : fh + 1#usize ⦃ fh1 => fh1.val = fh.val + 1 ⦄ := by
          step; omega
        apply WP.spec_bind hadd_fh
        intro fh1 hfh1
        have hu_mem : u ∈ fq.val := by
          rw [hu]; exact List.getElem_mem hfh_lt_fq_val
        have hu_n : u.val < live.val.length := hcur_side.q_lt u hu_mem
        have hu_off : u.val < offsets.val.length := by omega
        apply WP.spec_bind (Slice.index_usize_spec offsets u hu_off)
        intro idx hidx
        have hu1_max : u.val + 1 ≤ Usize.max := by
          have := offsets.property; omega
        have hadd_u : u + 1#usize ⦃ i1 => i1.val = u.val + 1 ⦄ := by
          step; omega
        apply WP.spec_bind hadd_u
        intro i1 hi1
        have hi1_off : i1.val < offsets.val.length := by omega
        apply WP.spec_bind (Slice.index_usize_spec offsets i1 hi1_off)
        intro end_e hend_e
        apply WP.spec_bind
          (bidis_scan_fwd_spec edges live n bwd_vis u end_e fv fp fq n idx fwd_end.val
            hn hbwd_len hu_n le_rfl hcur_side hend_le_fq)
        rintro ⟨fv1, fp1, fq1, m1⟩ ⟨h1_side, h1_mle, h1_pref, h1_take, _, h1_scan⟩
        change ok (cont (fv1, fp1, fq1, fh1, m1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        dsimp only at h1_scan hcur_eq ⊢
        have hmeas : measure (fv1, fp1, fq1, fh1, m1) < measure (fv, fp, fq, fh, m) := by
          simp only [measure, hfh1]; omega
        have hfh_lt_val : fh.val < fwd_end.val := hfh_lt
        refine ⟨⟨h1_side, by omega, by omega,
          h1_pref, h1_take.trans hcur_take, h1_mle, ?_, ?_, ?_⟩, hmeas⟩
        · intro hmeet hlt; right
          rcases hcur_lt hmeet hlt with h | h <;> omega
        · intro _ hmeet
          rcases hcur_lt hmeet (by omega) with h | h <;> omega
        · have hdrop_fh : ((fq.val.take fwd_end.val).drop fh.val).map (·.val) =
              u.val :: ((fq.val.take fwd_end.val).drop (fh.val + 1)).map (·.val) := by
            have hlt_take : fh.val < (fq.val.take fwd_end.val).length := by
              rw [List.length_take]; omega
            rw [List.drop_eq_getElem_cons hlt_take, List.map_cons,
              List.getElem_take, ← hu]
          have htake_eq : fq1.val.take fwd_end.val = fq.val.take fwd_end.val := h1_take
          have hdrop_fh1 : ((fq1.val.take fwd_end.val).drop fh1.val).map (·.val) =
              ((fq.val.take fwd_end.val).drop (fh.val + 1)).map (·.val) := by
            rw [htake_eq, hfh1]
          have hnbrs : sliceList (bidisEdgesOnlyCsr edges live).edges idx.val
              (min end_e.val edges.val.length) = g.neighbors u.val :=
            sliceList_bidis_edges hc u idx end_e (by omega) hidx (by convert hend_e using 2; exact hi1.symm)
          have hcongr := bidisEdgesOnlyCsr_congr (offsets := offsets) (edges := edges) (live := live)
            (g.neighbors u.val) (visitedFn fv) (visitedFn bwd_vis) (parentFn fp n.val) u.val
            ((fq.val.drop fwd_end.val).map (·.val)) none
          simp only [eq_self, ↓reduceIte] at h1_scan
          rw [hnbrs] at h1_scan
          simp only [hm_eq, ↓reduceIte] at hcur_eq
          rw [hdrop_fh] at hcur_eq
          simp only [bidisExpandLevel] at hcur_eq
          have hfv1_fun : visitedFn fv1 =
              (bidisScanNeighbors g (g.neighbors u.val) (visitedFn fv) (visitedFn bwd_vis)
                (parentFn fp n.val) u.val ((fq.val.drop fwd_end.val).map (·.val)) none).1 := by
            funext x; rw [h1_scan.1 x, hcongr]
          have hfp1_fun : parentFn fp1 n.val =
              (bidisScanNeighbors g (g.neighbors u.val) (visitedFn fv) (visitedFn bwd_vis)
                (parentFn fp n.val) u.val ((fq.val.drop fwd_end.val).map (·.val)) none).2.1 := by
            funext x; rw [h1_scan.2.1 x, hcongr]
          have hfq1_drop : (fq1.val.drop fwd_end.val).map (·.val) =
              (bidisScanNeighbors g (g.neighbors u.val) (visitedFn fv) (visitedFn bwd_vis)
                (parentFn fp n.val) u.val ((fq.val.drop fwd_end.val).map (·.val)) none).2.2.1 := by
            rw [h1_scan.2.2.1, hcongr]
          have hm1_eq : (if m1.val = n.val then none else some m1.val) =
              (bidisScanNeighbors g (g.neighbors u.val) (visitedFn fv) (visitedFn bwd_vis)
                (parentFn fp n.val) u.val ((fq.val.drop fwd_end.val).map (·.val)) none).2.2.2 := by
            rw [h1_scan.2.2.2, hcongr]
          rw [hdrop_fh1, hfv1_fun, hfp1_fun, hfq1_drop, hm1_eq]
          exact hcur_eq
      · simp only [hfh_lt, ↓reduceIte, WP.spec_ok]
        have hfh_eq : fh = fwd_end := UScalar.eq_of_val_eq (by scalar_tac)
        have hempty : ((fq.val.take fwd_end.val).drop fh.val).map (·.val) = [] := by
          rw [hfh_eq, List.drop_eq_nil_of_le (by rw [List.length_take]; omega), List.map_nil]
        dsimp only at hcur_eq ⊢
        rw [hempty, hm_eq] at hcur_eq
        simp only [bidisExpandLevel, ↓reduceIte] at hcur_eq
        refine ⟨hcur_side, hfh_le, hend_le_fq, le_rfl, fun hmeet hlt => by
          rcases hcur_lt hmeet hlt with h | h
          · rw [hfh_eq] at h; omega
          · exact h, fun _ => hfh_eq,
          fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
          hcur_eq.2.2.1, hcur_eq.2.2.2⟩
    · simp only [hm_eq, ↓reduceIte, WP.spec_ok]
      have hm_ne : m.val ≠ n.val := fun h => hm_eq (UScalar.eq_of_val_eq h)
      dsimp only at hcur_eq ⊢
      simp only [hm_ne, ↓reduceIte] at hcur_eq ⊢
      cases hfront : ((fq.val.take fwd_end.val).drop fh.val).map (·.val) with
      | nil =>
          rw [hfront] at hcur_eq
          simp only [bidisExpandLevel] at hcur_eq
          exact ⟨hcur_side, hfh_le, hend_le_fq, hm_le, fun hmeet _ => hfh_gt (by omega) hmeet,
            fun hm' => False.elim hm',
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
      | cons _ _ =>
          rw [hfront] at hcur_eq
          simp only [bidisExpandLevel] at hcur_eq
          exact ⟨hcur_side, hfh_le, hend_le_fq, hm_le, fun hmeet _ => hfh_gt (by omega) hmeet,
            fun hm' => False.elim hm',
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
  · refine ⟨hside, le_rfl, hhead_le, hend_le, rfl, hmeet_le, fun _ _ => Or.inl rfl,
      fun hlt hmeet => by omega,
      fun _ => rfl, fun _ => rfl, rfl, rfl⟩

private theorem bidis_expand_bwd_spec
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (fwd_vis bwd_vis : alloc.vec.Vec Bool)
    (bwd_parent : alloc.vec.Vec Std.Usize) (bwd_queue : alloc.vec.Vec Std.Usize)
    (bwd_head meet bwd_end : Std.Usize)
    (hn : n.val = live.val.length)
    (hroff : n.val < rev_offsets.val.length)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (hfwd_len : fwd_vis.val.length = live.val.length)
    (hmeet_le : meet.val ≤ n.val)
    (hside : BidisSideInv live bwd_vis bwd_parent bwd_queue)
    (hhead_le : bwd_head.val ≤ bwd_end.val)
    (hend_le : bwd_end.val ≤ bwd_queue.val.length) :
    bidis_csr_loop0_loop1 rev_offsets rev_edges live n fwd_vis bwd_vis bwd_parent bwd_queue bwd_head meet bwd_end ⦃ res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.1.val ≤ bwd_end.val ∧
      bwd_end.val ≤ res.2.2.1.val.length ∧
      res.2.2.2.2.val ≤ n.val ∧
      (meet.val = n.val → bwd_head.val < bwd_end.val → bwd_head.val + 1 ≤ res.2.2.2.1.val) ∧
      (res.2.2.2.2.val = n.val → res.2.2.2.1 = bwd_end) ∧
      (let gRev := (slicesToCsr rev_offsets rev_edges live).toGraph
       let front := ((bwd_queue.val.take bwd_end.val).drop bwd_head.val).map (·.val)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.2.val = n.val then none else some res.2.2.2.2.val
       let r := bidisExpandLevel gRev front (visitedFn bwd_vis) (visitedFn fwd_vis)
                  (parentFn bwd_parent n.val) ((bwd_queue.val.drop bwd_end.val).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop bwd_end.val).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2) ⦄ := by
  let gRev := (slicesToCsr rev_offsets rev_edges live).toGraph
  have _ := hroff
  have hroff_sz : rev_offsets.val.length = live.val.length + 1 := by
    simpa [slicesToCsr] using hcRev.1
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Prop :=
    fun (bv, bp, bq, bh, m) =>
      BidisSideInv live bv bp bq ∧
      bwd_head.val ≤ bh.val ∧
      bh.val ≤ bwd_end.val ∧
      bwd_end.val ≤ bq.val.length ∧
      bq.val.take bwd_end.val = bwd_queue.val.take bwd_end.val ∧
      m.val ≤ n.val ∧
      (meet.val = n.val → bwd_head.val < bwd_end.val →
        (bh.val = bwd_head.val ∨ bwd_head.val + 1 ≤ bh.val)) ∧
      (m.val < n.val → meet.val = n.val → bwd_head.val + 1 ≤ bh.val) ∧
      (let mCur : Option Nat := if m.val = n.val then none else some m.val
       let r := bidisExpandLevel gRev ((bq.val.take bwd_end.val).drop bh.val |>.map (·.val))
                  (visitedFn bv) (visitedFn fwd_vis) (parentFn bp n.val)
                  ((bq.val.drop bwd_end.val).map (·.val)) mCur
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let r0 := bidisExpandLevel gRev ((bwd_queue.val.take bwd_end.val).drop bwd_head.val |>.map (·.val))
                   (visitedFn bwd_vis) (visitedFn fwd_vis) (parentFn bwd_parent n.val)
                   ((bwd_queue.val.drop bwd_end.val).map (·.val)) m0
       (∀ x, r.1 x = r0.1 x) ∧
       (∀ x, r.2.1 x = r0.2.1 x) ∧
       r.2.2.1 = r0.2.2.1 ∧
       r.2.2.2 = r0.2.2.2)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, bh, _) => bwd_end.val - bh.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      BidisSideInv live res.1 res.2.1 res.2.2.1 ∧
      res.2.2.2.1.val ≤ bwd_end.val ∧
      bwd_end.val ≤ res.2.2.1.val.length ∧
      res.2.2.2.2.val ≤ n.val ∧
      (meet.val = n.val → bwd_head.val < bwd_end.val → bwd_head.val + 1 ≤ res.2.2.2.1.val) ∧
      (res.2.2.2.2.val = n.val → res.2.2.2.1 = bwd_end) ∧
      (let front := ((bwd_queue.val.take bwd_end.val).drop bwd_head.val).map (·.val)
       let m0 : Option Nat := if meet.val = n.val then none else some meet.val
       let m1 : Option Nat := if res.2.2.2.2.val = n.val then none else some res.2.2.2.2.val
       let r := bidisExpandLevel gRev front (visitedFn bwd_vis) (visitedFn fwd_vis)
                  (parentFn bwd_parent n.val) ((bwd_queue.val.drop bwd_end.val).map (·.val)) m0
       (∀ x, visitedFn res.1 x = r.1 x) ∧
       (∀ x, parentFn res.2.1 n.val x = r.2.1 x) ∧
       (res.2.2.1.val.drop bwd_end.val).map (·.val) = r.2.2.1 ∧
       m1 = r.2.2.2))
    (fun (bv, bp, bq, bh, m) =>
      bidis_csr_loop0_loop1.body rev_offsets rev_edges live n fwd_vis bwd_end bv bp bq bh m)
    (bwd_vis, bwd_parent, bwd_queue, bwd_head, meet)
  apply hloop
  · rintro ⟨bv, bp, bq, bh, m⟩ ⟨hcur_side, hbh_ge, hbh_le, hend_le_bq, hcur_take, hm_le, hcur_lt, hbh_gt, hcur_eq⟩
    unfold bidis_csr_loop0_loop1.body
    by_cases hm_eq : m = n
    · simp only [hm_eq, ↓reduceIte]
      by_cases hbh_lt : bh < bwd_end
      · simp only [hbh_lt, ↓reduceIte, alloc.vec.Vec.index_slice_index]
        have hbh_lt_val : bh.val < bwd_end.val := hbh_lt
        have hbh_lt_bq : bh.val < bq.length := by
          change bh.val < bq.val.length; omega
        have hbh_lt_bq_val : bh.val < bq.val.length := hbh_lt_bq
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec bq bh hbh_lt_bq)
        intro u hu
        have hbh1_max : bh.val + 1 ≤ Usize.max := by
          have := live.property
          have := hcur_side.q_le
          omega
        have hadd_bh : bh + 1#usize ⦃ bh1 => bh1.val = bh.val + 1 ⦄ := by
          step; omega
        apply WP.spec_bind hadd_bh
        intro bh1 hbh1
        have hu_mem : u ∈ bq.val := by
          rw [hu]; exact List.getElem_mem hbh_lt_bq_val
        have hu_n : u.val < live.val.length := hcur_side.q_lt u hu_mem
        have hu_off : u.val < rev_offsets.val.length := by omega
        apply WP.spec_bind (Slice.index_usize_spec rev_offsets u hu_off)
        intro idx hidx
        have hu1_max : u.val + 1 ≤ Usize.max := by
          have := rev_offsets.property; omega
        have hadd_u : u + 1#usize ⦃ i1 => i1.val = u.val + 1 ⦄ := by
          step; omega
        apply WP.spec_bind hadd_u
        intro i1 hi1
        have hi1_off : i1.val < rev_offsets.val.length := by omega
        apply WP.spec_bind (Slice.index_usize_spec rev_offsets i1 hi1_off)
        intro end_e hend_e
        apply WP.spec_bind
          (bidis_scan_bwd_spec rev_edges live n fwd_vis u end_e bv bp bq n idx bwd_end.val
            hn hfwd_len hu_n le_rfl hcur_side hend_le_bq)
        rintro ⟨bv1, bp1, bq1, m1⟩ ⟨h1_side, h1_mle, h1_pref, h1_take, _, h1_scan⟩
        change ok (cont (bv1, bp1, bq1, bh1, m1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        dsimp only at h1_scan hcur_eq ⊢
        have hmeas : measure (bv1, bp1, bq1, bh1, m1) < measure (bv, bp, bq, bh, m) := by
          simp only [measure, hbh1]; omega
        have hbh_lt_val : bh.val < bwd_end.val := hbh_lt
        refine ⟨⟨h1_side, by omega, by omega,
          h1_pref, h1_take.trans hcur_take, h1_mle, ?_, ?_, ?_⟩, hmeas⟩
        · intro hmeet hlt; right
          rcases hcur_lt hmeet hlt with h | h <;> omega
        · intro _ hmeet
          rcases hcur_lt hmeet (by omega) with h | h <;> omega
        · have hdrop_bh : ((bq.val.take bwd_end.val).drop bh.val).map (·.val) =
              u.val :: ((bq.val.take bwd_end.val).drop (bh.val + 1)).map (·.val) := by
            have hlt_take : bh.val < (bq.val.take bwd_end.val).length := by
              rw [List.length_take]; omega
            rw [List.drop_eq_getElem_cons hlt_take, List.map_cons,
              List.getElem_take, ← hu]
          have htake_eq : bq1.val.take bwd_end.val = bq.val.take bwd_end.val := h1_take
          have hdrop_bh1 : ((bq1.val.take bwd_end.val).drop bh1.val).map (·.val) =
              ((bq.val.take bwd_end.val).drop (bh.val + 1)).map (·.val) := by
            rw [htake_eq, hbh1]
          have hnbrs : sliceList (bidisEdgesOnlyCsr rev_edges live).edges idx.val
              (min end_e.val rev_edges.val.length) = gRev.neighbors u.val :=
            sliceList_bidis_edges hcRev u idx end_e (by omega) hidx (by convert hend_e using 2; exact hi1.symm)
          have hcongr := bidisEdgesOnlyCsr_congr (offsets := rev_offsets) (edges := rev_edges) (live := live)
            (gRev.neighbors u.val) (visitedFn bv) (visitedFn fwd_vis) (parentFn bp n.val) u.val
            ((bq.val.drop bwd_end.val).map (·.val)) none
          simp only [eq_self, ↓reduceIte] at h1_scan
          rw [hnbrs] at h1_scan
          simp only [hm_eq, ↓reduceIte] at hcur_eq
          rw [hdrop_bh] at hcur_eq
          simp only [bidisExpandLevel] at hcur_eq
          have hbv1_fun : visitedFn bv1 =
              (bidisScanNeighbors gRev (gRev.neighbors u.val) (visitedFn bv) (visitedFn fwd_vis)
                (parentFn bp n.val) u.val ((bq.val.drop bwd_end.val).map (·.val)) none).1 := by
            funext x; rw [h1_scan.1 x, hcongr]
          have hbp1_fun : parentFn bp1 n.val =
              (bidisScanNeighbors gRev (gRev.neighbors u.val) (visitedFn bv) (visitedFn fwd_vis)
                (parentFn bp n.val) u.val ((bq.val.drop bwd_end.val).map (·.val)) none).2.1 := by
            funext x; rw [h1_scan.2.1 x, hcongr]
          have hbq1_drop : (bq1.val.drop bwd_end.val).map (·.val) =
              (bidisScanNeighbors gRev (gRev.neighbors u.val) (visitedFn bv) (visitedFn fwd_vis)
                (parentFn bp n.val) u.val ((bq.val.drop bwd_end.val).map (·.val)) none).2.2.1 := by
            rw [h1_scan.2.2.1, hcongr]
          have hm1_eq : (if m1.val = n.val then none else some m1.val) =
              (bidisScanNeighbors gRev (gRev.neighbors u.val) (visitedFn bv) (visitedFn fwd_vis)
                (parentFn bp n.val) u.val ((bq.val.drop bwd_end.val).map (·.val)) none).2.2.2 := by
            rw [h1_scan.2.2.2, hcongr]
          rw [hdrop_bh1, hbv1_fun, hbp1_fun, hbq1_drop, hm1_eq]
          exact hcur_eq
      · simp only [hbh_lt, ↓reduceIte, WP.spec_ok]
        have hbh_eq : bh = bwd_end := UScalar.eq_of_val_eq (by scalar_tac)
        have hempty : ((bq.val.take bwd_end.val).drop bh.val).map (·.val) = [] := by
          rw [hbh_eq, List.drop_eq_nil_of_le (by rw [List.length_take]; omega), List.map_nil]
        dsimp only at hcur_eq ⊢
        rw [hempty, hm_eq] at hcur_eq
        simp only [bidisExpandLevel, ↓reduceIte] at hcur_eq
        refine ⟨hcur_side, hbh_le, hend_le_bq, le_rfl, fun hmeet hlt => by
          rcases hcur_lt hmeet hlt with h | h
          · rw [hbh_eq] at h; omega
          · exact h, fun _ => hbh_eq,
          fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
          hcur_eq.2.2.1, hcur_eq.2.2.2⟩
    · simp only [hm_eq, ↓reduceIte, WP.spec_ok]
      have hm_ne : m.val ≠ n.val := fun h => hm_eq (UScalar.eq_of_val_eq h)
      dsimp only at hcur_eq ⊢
      simp only [hm_ne, ↓reduceIte] at hcur_eq ⊢
      cases hfront : ((bq.val.take bwd_end.val).drop bh.val).map (·.val) with
      | nil =>
          rw [hfront] at hcur_eq
          simp only [bidisExpandLevel] at hcur_eq
          exact ⟨hcur_side, hbh_le, hend_le_bq, hm_le, fun hmeet _ => hbh_gt (by omega) hmeet,
            fun hm' => False.elim hm',
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
      | cons _ _ =>
          rw [hfront] at hcur_eq
          simp only [bidisExpandLevel] at hcur_eq
          exact ⟨hcur_side, hbh_le, hend_le_bq, hm_le, fun hmeet _ => hbh_gt (by omega) hmeet,
            fun hm' => False.elim hm',
            fun x => hcur_eq.1 x, fun x => hcur_eq.2.1 x,
            hcur_eq.2.2.1, hcur_eq.2.2.2⟩
  · refine ⟨hside, le_rfl, hhead_le, hend_le, rfl, hmeet_le, fun _ _ => Or.inl rfl,
      fun hlt hmeet => by omega,
      fun _ => rfl, fun _ => rfl, rfl, rfl⟩

/-! ### Outer Bidirectional Search Loop (`bidis_csr_loop0`) -/

private theorem bidisExpandLevel_congr (g : Graph) :
    ∀ (front : List Nat) (vis1 vis2 otherVis1 otherVis2 : Nat → Bool)
      (par1 par2 : Nat → Nat) (next : List Nat) (m : Option Nat),
      (∀ x, vis1 x = vis2 x) →
      (∀ x, otherVis1 x = otherVis2 x) →
      (∀ x, par1 x = par2 x) →
      bidisExpandLevel g front vis1 otherVis1 par1 next m =
      bidisExpandLevel g front vis2 otherVis2 par2 next m := by
  intro front vis1 vis2 otherVis1 otherVis2 par1 par2 next m hv ho hp
  have hv_eq : vis1 = vis2 := funext hv
  have ho_eq : otherVis1 = otherVis2 := funext ho
  have hp_eq : par1 = par2 := funext hp
  subst hv_eq ho_eq hp_eq
  rfl

private theorem bidis_loop0_spec
    (offsets edges rev_offsets rev_edges : Slice Std.Usize)
    (live : Slice Bool) (n : Std.Usize)
    (fwd_vis bwd_vis : alloc.vec.Vec Bool)
    (fwd_parent bwd_parent : alloc.vec.Vec Std.Usize)
    (fwd_queue bwd_queue : alloc.vec.Vec Std.Usize)
    (fwd_head bwd_head meet : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hroff : n.val < rev_offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (hsideF : BidisSideInv live fwd_vis fwd_parent fwd_queue)
    (hsideB : BidisSideInv live bwd_vis bwd_parent bwd_queue)
    (hfh_le : fwd_head.val ≤ fwd_queue.val.length)
    (hbh_le : bwd_head.val ≤ bwd_queue.val.length)
    (hmeet_eq : meet = n) :
    bidis_csr_loop0 offsets edges rev_offsets rev_edges live n
      fwd_vis bwd_vis fwd_parent bwd_parent fwd_queue bwd_queue fwd_head bwd_head meet ⦃ res =>
      res.1.val.length = live.val.length ∧
      res.2.1.val.length = live.val.length ∧
      res.2.2.val ≤ live.val.length ∧
      (let g := (slicesToCsr offsets edges live).toGraph
       let gRev := (slicesToCsr rev_offsets rev_edges live).toGraph
       let fuel := live.val.length - fwd_head.val
       let targetRes := bidisLoop g gRev fuel (visitedFn fwd_vis) (visitedFn bwd_vis)
         (parentFn fwd_parent live.val.length) (parentFn bwd_parent live.val.length)
         ((fwd_queue.val.drop fwd_head.val).map (·.val))
         ((bwd_queue.val.drop bwd_head.val).map (·.val))
       (if res.2.2.val = live.val.length then none
        else some (res.2.2.val, parentFn res.1 live.val.length, parentFn res.2.1 live.val.length)) = targetRes) ⦄ := by
  let g := (slicesToCsr offsets edges live).toGraph
  let gRev := (slicesToCsr rev_offsets rev_edges live).toGraph
  let targetRes := bidisLoop g gRev (live.val.length - fwd_head.val)
    (visitedFn fwd_vis) (visitedFn bwd_vis)
    (parentFn fwd_parent live.val.length) (parentFn bwd_parent live.val.length)
    ((fwd_queue.val.drop fwd_head.val).map (·.val))
    ((bwd_queue.val.drop bwd_head.val).map (·.val))
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize ×
      Std.Usize × Std.Usize × Std.Usize) → Prop :=
    fun (fv, bv, fp, bp, fq, bq, fh, bh, m) =>
      BidisSideInv live fv fp fq ∧
      BidisSideInv live bv bp bq ∧
      fh.val ≤ fq.val.length ∧
      bh.val ≤ bq.val.length ∧
      m.val ≤ n.val ∧
      (if m.val = n.val then
        ∃ fuel, live.val.length - fh.val ≤ fuel ∧
          bidisLoop g gRev fuel (visitedFn fv) (visitedFn bv)
            (parentFn fp live.val.length) (parentFn bp live.val.length)
            ((fq.val.drop fh.val).map (·.val)) ((bq.val.drop bh.val).map (·.val)) = targetRes
       else
        some (m.val, parentFn fp live.val.length, parentFn bp live.val.length) = targetRes)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize ×
      Std.Usize × Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, _, _, _, fh, _, _) => live.val.length - fh.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      res.1.val.length = live.val.length ∧
      res.2.1.val.length = live.val.length ∧
      res.2.2.val ≤ live.val.length ∧
      (if res.2.2.val = live.val.length then none
       else some (res.2.2.val, parentFn res.1 live.val.length, parentFn res.2.1 live.val.length)) = targetRes)
    (fun (fv, bv, fp, bp, fq, bq, fh, bh, m) =>
      bidis_csr_loop0.body offsets edges rev_offsets rev_edges live n fv bv fp bp fq bq fh bh m)
    (fwd_vis, bwd_vis, fwd_parent, bwd_parent, fwd_queue, bwd_queue, fwd_head, bwd_head, meet)
  apply hloop
  · rintro ⟨fv, bv, fp, bp, fq, bq, fh, bh, m⟩
      ⟨hcur_sideF, hcur_sideB, hcur_fh, hcur_bh, hm_le, hcur_res⟩
    unfold bidis_csr_loop0.body
    by_cases hm_eq : m = n
    · simp only [hm_eq, ↓reduceIte]
      have hm_val : m.val = n.val := by rw [hm_eq]
      simp only [hm_val, ↓reduceIte] at hcur_res
      by_cases hfh_lt : fh < fq.len
      · simp only [hfh_lt, ↓reduceIte]
        by_cases hbh_lt : bh < bq.len
        · simp only [hbh_lt, ↓reduceIte]
          have hfh_lt_val : fh.val < fq.val.length := by scalar_tac
          have hbh_lt_val : bh.val < bq.val.length := by scalar_tac
          have hfq_le : fq.val.length ≤ live.val.length := hcur_sideF.q_le
          rcases hcur_res with ⟨fuel, hfuel_le, hcur_res⟩
          have hfuel_pos : ∃ k, fuel = k + 1 := ⟨fuel - 1, by omega⟩
          rcases hfuel_pos with ⟨fuel', hfuel_eq⟩
          rw [hfuel_eq] at hcur_res
          have hff_ne : ((fq.val.drop fh.val).map (·.val)).isEmpty = false := by
            cases hdrop : fq.val.drop fh.val with
            | nil => have := List.drop_eq_nil_iff.mp hdrop; omega
            | cons _ _ => simp
          have hbf_ne : ((bq.val.drop bh.val).map (·.val)).isEmpty = false := by
            cases hdrop : bq.val.drop bh.val with
            | nil => have := List.drop_eq_nil_iff.mp hdrop; omega
            | cons _ _ => simp
          simp only [bidisLoop, hff_ne, hbf_ne, Bool.or_self, Bool.false_eq_true, ↓reduceIte] at hcur_res
          have htake_fq : fq.val.take fq.len.val = fq.val := by simp
          have hdrop_fq : fq.val.drop fq.len.val = [] := by simp
          apply WP.spec_bind
            (bidis_expand_fwd_spec offsets edges live n fv bv fp fq fh n fq.len
              hn hoff hc hcur_sideB.vis_len le_rfl hcur_sideF hcur_fh (by simp))
          rintro ⟨fv1, fp1, fq1, fh1, m1⟩
            ⟨h1_sideF, h1_fh_le, h1_end_le, h1_mle, h1_fh_step, h1_fh_end, h1_exp⟩
          dsimp only at h1_exp ⊢
          have h1_fh_gt : fh.val + 1 ≤ fh1.val := h1_fh_step rfl hfh_lt_val
          have hmeas : live.val.length - fh1.val < live.val.length - fh.val := by
            have := h1_sideF.q_le; omega
          have htake_drop_f : ((fq.val.take fq.len.val).drop fh.val).map (·.val) =
              (fq.val.drop fh.val).map (·.val) := by rw [htake_fq]
          have hdrop_empty_f : (fq.val.drop fq.len.val).map (·.val) = [] := by
            rw [hdrop_fq, List.map_nil]
          rw [htake_drop_f, hdrop_empty_f] at h1_exp
          simp only [↓reduceIte] at h1_exp
          have h1_exp_eq := bidisExpandLevel_congr g ((fq.val.drop fh.val).map (·.val))
            (visitedFn fv) (visitedFn fv) (visitedFn bv) (visitedFn bv)
            (parentFn fp n.val) (parentFn fp live.val.length) [] none
            (fun _ => rfl) (fun _ => rfl) (fun _ => by rw [hn])
          change (if m1 = n then do
              let (bwd_vis1, bwd_parent1, bwd_queue1, bwd_head1, meet2) ←
                bidis_csr_loop0_loop1 rev_offsets rev_edges live n fv1 bv bp bq bh m1 bq.len
              ok (cont (fv1, bwd_vis1, fp1, bwd_parent1, fq1, bwd_queue1, fh1, bwd_head1, meet2))
            else ok (cont (fv1, bv, fp1, bp, fq1, bq, fh1, bh, m1))) ⦃ _ ⦄
          by_cases hm1_eq : m1 = n
          · simp only [hm1_eq, ↓reduceIte]
            have hm1_val : m1.val = n.val := by rw [hm1_eq]
            have hfh1_eq_len : fh1 = fq.len := h1_fh_end hm1_val
            have hm1_none : (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).2.2.2 = none := by
              rw [← h1_exp_eq, ← h1_exp.2.2.2, hm1_val]; simp
            rw [hm1_none] at hcur_res
            dsimp only at hcur_res
            have htake_bq : bq.val.take bq.len.val = bq.val := by simp
            have hdrop_bq : bq.val.drop bq.len.val = [] := by simp
            apply WP.spec_bind
              (bidis_expand_bwd_spec rev_offsets rev_edges live n fv1 bv bp bq bh n bq.len
                hn hroff hcRev h1_sideF.vis_len le_rfl hcur_sideB hcur_bh (by simp))
            rintro ⟨bv1, bp1, bq1, bh1, m2⟩
              ⟨h2_sideB, h2_bh_le, h2_end_le, h2_mle, _, h2_bh_end, h2_exp⟩
            change ok (cont (fv1, bv1, fp1, bp1, fq1, bq1, fh1, bh1, m2)) ⦃ _ ⦄
            rw [WP.spec_ok]
            dsimp only at h2_exp
            have htake_drop_b : ((bq.val.take bq.len.val).drop bh.val).map (·.val) =
                (bq.val.drop bh.val).map (·.val) := by rw [htake_bq]
            have hdrop_empty_b : (bq.val.drop bq.len.val).map (·.val) = [] := by
              rw [hdrop_bq, List.map_nil]
            rw [htake_drop_b, hdrop_empty_b] at h2_exp
            simp only [↓reduceIte] at h2_exp
            have hfv1_match : ∀ x, visitedFn fv1 x =
                (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                  (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1 x := by
              intro x; rw [h1_exp.1 x, h1_exp_eq]
            have hfp1_match : ∀ x, parentFn fp1 live.val.length x =
                (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                  (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).2.1 x := by
              intro x; rw [← hn, h1_exp.2.1 x, h1_exp_eq]
            have hfq1_match : (fq1.val.drop fh1.val).map (·.val) =
                (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                  (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).2.2.1 := by
              rw [hfh1_eq_len, h1_exp.2.2.1, h1_exp_eq]
            have h2_exp_eq := bidisExpandLevel_congr gRev ((bq.val.drop bh.val).map (·.val))
              (visitedFn bv) (visitedFn bv) (visitedFn fv1)
              (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1
              (parentFn bp n.val) (parentFn bp live.val.length) [] none
              (fun _ => rfl) hfv1_match (fun _ => by rw [hn])
            dsimp only at h1_fh_le h1_end_le h2_bh_le h2_end_le h2_mle h2_exp
            refine ⟨⟨h1_sideF, h2_sideB, by omega, by omega, h2_mle, ?_⟩, hmeas⟩
            by_cases hm2_val : m2.val = n.val
            · simp only [hm2_val, ↓reduceIte]
              have hbh1_eq_len : bh1 = bq.len := h2_bh_end hm2_val
              have hm2_none : (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val))
                  (visitedFn bv)
                  (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                    (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1
                  (parentFn bp live.val.length) [] none).2.2.2 = none := by
                rw [← h2_exp_eq, ← h2_exp.2.2.2, hm2_val]; simp
              rw [hm2_none] at hcur_res
              dsimp only at hcur_res
              refine ⟨fuel', by omega, ?_⟩
              have hfv1_eq : visitedFn fv1 =
                  (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                    (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1 :=
                funext hfv1_match
              have hbv1_eq : visitedFn bv1 =
                  (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val)) (visitedFn bv)
                    (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                      (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1
                    (parentFn bp live.val.length) [] none).1 := by
                funext x; rw [h2_exp.1 x, h2_exp_eq]
              have hfp1_eq : parentFn fp1 live.val.length =
                  (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                    (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).2.1 :=
                funext hfp1_match
              have hbp1_eq : parentFn bp1 live.val.length =
                  (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val)) (visitedFn bv)
                    (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                      (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1
                    (parentFn bp live.val.length) [] none).2.1 := by
                have h2_21 : ∀ x, parentFn bp1 live.val.length x =
                    (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val)) (visitedFn bv) (visitedFn fv1)
                      (parentFn bp n.val) [] none).2.1 x := by
                  simpa [hn] using h2_exp.2.1
                funext x; rw [h2_21 x, h2_exp_eq]
              have hbq1_match : (bq1.val.drop bh1.val).map (·.val) =
                  (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val)) (visitedFn bv)
                    (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                      (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1
                    (parentFn bp live.val.length) [] none).2.2.1 := by
                rw [hbh1_eq_len]
                simpa [gRev] using h2_exp.2.2.1.trans (congrArg (·.2.2.1) h2_exp_eq)
              rw [hfv1_eq, hbv1_eq, hfp1_eq, hbp1_eq, hfq1_match, hbq1_match]
              exact hcur_res
            · simp only [hm2_val, ↓reduceIte]
              have hm2_some : (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val))
                  (visitedFn bv)
                  (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                    (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).1
                  (parentFn bp live.val.length) [] none).2.2.2 = some m2.val := by
                rw [← h2_exp_eq, ← h2_exp.2.2.2]; simp [hm2_val]
              rw [hm2_some] at hcur_res
              dsimp only at hcur_res
              rw [← hcur_res]
              simp only [Option.some.injEq, Prod.mk.injEq]
              refine ⟨trivial, funext hfp1_match, ?_⟩
              have h2_21 : ∀ x, parentFn bp1 live.val.length x =
                  (bidisExpandLevel gRev ((bq.val.drop bh.val).map (·.val)) (visitedFn bv) (visitedFn fv1)
                    (parentFn bp n.val) [] none).2.1 x := by
                simpa [hn] using h2_exp.2.1
              funext x; rw [h2_21 x, h2_exp_eq]
          · split
            · contradiction
            · rw [WP.spec_ok]
              have hm1_val : m1.val ≠ n.val := fun h => hm1_eq (UScalar.eq_of_val_eq h)
              have hm1_some : (bidisExpandLevel g ((fq.val.drop fh.val).map (·.val))
                  (visitedFn fv) (visitedFn bv) (parentFn fp live.val.length) [] none).2.2.2 = some m1.val := by
                rw [← h1_exp_eq, ← h1_exp.2.2.2]; simp [hm1_val]
              rw [hm1_some] at hcur_res
              dsimp only at hcur_res
              dsimp only at h1_fh_le h1_end_le h1_mle
              refine ⟨⟨h1_sideF, hcur_sideB, by omega, hcur_bh, h1_mle, ?_⟩, hmeas⟩
              simp only [hm1_val, ↓reduceIte]
              rw [← hcur_res]
              simp only [Option.some.injEq, Prod.mk.injEq]
              refine ⟨trivial, ?_, trivial⟩
              funext x; rw [← hn, h1_exp.2.1 x, h1_exp_eq]
        · simp only [hbh_lt, ↓reduceIte, WP.spec_ok]
          rcases hcur_res with ⟨fuel, _, hcur_res⟩
          have hbh_ge : bq.val.length ≤ bh.val := by scalar_tac
          have hbf_empty : (List.drop bh.val (bq.val.map (·.val))).isEmpty = true := by
            rw [← List.map_drop, List.drop_eq_nil_of_le hbh_ge]; simp
          have hloop_none : bidisLoop g gRev fuel (visitedFn fv) (visitedFn bv)
              (parentFn fp live.val.length) (parentFn bp live.val.length)
              ((fq.val.drop fh.val).map (·.val)) ((bq.val.drop bh.val).map (·.val)) = none := by
            cases fuel with
            | zero => rfl
            | succ _ => simp [bidisLoop, hbf_empty]
          rw [hloop_none] at hcur_res
          refine ⟨hcur_sideF.par_len, hcur_sideB.par_len, by rw [← hn], ?_⟩
          simp [← hn, ← hcur_res]
      · simp only [hfh_lt, ↓reduceIte, WP.spec_ok]
        rcases hcur_res with ⟨fuel, _, hcur_res⟩
        have hfh_ge : fq.val.length ≤ fh.val := by scalar_tac
        have hff_empty : (List.drop fh.val (fq.val.map (·.val))).isEmpty = true := by
          rw [← List.map_drop, List.drop_eq_nil_of_le hfh_ge]; simp
        have hloop_none : bidisLoop g gRev fuel (visitedFn fv) (visitedFn bv)
            (parentFn fp live.val.length) (parentFn bp live.val.length)
            ((fq.val.drop fh.val).map (·.val)) ((bq.val.drop bh.val).map (·.val)) = none := by
          cases fuel with
          | zero => rfl
          | succ _ => simp [bidisLoop, hff_empty]
        rw [hloop_none] at hcur_res
        refine ⟨hcur_sideF.par_len, hcur_sideB.par_len, by rw [← hn], ?_⟩
        simp [← hn, ← hcur_res]
    · simp only [hm_eq, ↓reduceIte, WP.spec_ok]
      have hm_ne : m.val ≠ n.val := fun h => hm_eq (UScalar.eq_of_val_eq h)
      simp only [hm_ne, ↓reduceIte] at hcur_res
      refine ⟨hcur_sideF.par_len, hcur_sideB.par_len, by rw [← hn]; exact hm_le, ?_⟩
      simpa [← hn, hm_ne] using hcur_res
  · refine ⟨hsideF, hsideB, hfh_le, hbh_le, by rw [hmeet_eq], ?_⟩
    simp only [hmeet_eq, ↓reduceIte]
    exact ⟨live.val.length - fwd_head.val, le_rfl, rfl⟩

/-! ### Path Reconstruction Loops (`bidis_csr_loop1`, `bidis_csr_loop2`, `bidis_csr_loop3`) -/

private theorem bidis_loop1_spec
    (n : Std.Usize) (fwd_parent : alloc.vec.Vec Std.Usize)
    (rev_prefix : alloc.vec.Vec Std.Usize) (cur : Std.Usize)
    (hn_len : fwd_parent.val.length = n.val)
    (hpref_le : rev_prefix.val.length ≤ n.val) :
    bidis_csr_loop1 n fwd_parent rev_prefix cur ⦃ res =>
      res.val.length ≤ n.val ∧
      res.val.map (·.val) =
        followParent (parentFn fwd_parent n.val) n.val
          (n.val - rev_prefix.val.length) cur.val (rev_prefix.val.map (·.val)) ⦄ := by
  let target := followParent (parentFn fwd_parent n.val) n.val
    (n.val - rev_prefix.val.length) cur.val (rev_prefix.val.map (·.val))
  let inv : (alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (rp, c) =>
      rp.val.length ≤ n.val ∧
      followParent (parentFn fwd_parent n.val) n.val
        (n.val - rp.val.length) c.val (rp.val.map (·.val)) = target
  let measure : (alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (rp, _) => n.val - rp.val.length
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.length ≤ n.val ∧ res.val.map (·.val) = target)
    (fun (rp, c) => bidis_csr_loop1.body n fwd_parent rp c)
    (rev_prefix, cur)
  apply hloop
  · rintro ⟨rp, c⟩ ⟨hrp_le, hcur_eq⟩
    unfold bidis_csr_loop1.body
    by_cases hc_lt : c < n
    · simp only [hc_lt, ↓reduceIte]
      by_cases hi_lt : rp.len < n
      · simp only [hi_lt, ↓reduceIte]
        have hrp_lt : rp.val.length < n.val := by scalar_tac
        have hrp_max : rp.val.length < Usize.max := by scalar_tac
        apply WP.spec_bind (alloc.vec.Vec.push_spec rp c hrp_max)
        intro rp1 hrp1
        simp only [alloc.vec.Vec.index_slice_index]
        have hc_fp : c.val < fwd_parent.length := by
          change c.val < fwd_parent.val.length
          rw [hn_len]; scalar_tac
        have hc_fp_val : c.val < fwd_parent.val.length := hc_fp
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec fwd_parent c hc_fp)
        intro c1 hc1
        simp only [WP.spec_ok]
        have hrp1_val : rp1.val = rp.val ++ [c] := hrp1
        have hrp1_len : rp1.val.length = rp.val.length + 1 := by
          rw [hrp1_val, List.length_append, List.length_singleton]
        have hc1_eq : c1.val = parentFn fwd_parent n.val c.val := by
          simp [parentFn, hc_fp_val, ← hc1]
        have hfuel_eq : n.val - rp.val.length = (n.val - rp1.val.length) + 1 := by omega
        have hmeas : measure (rp1, c1) < measure (rp, c) := by
          simp only [measure, hrp1_len]; omega
        refine ⟨⟨by omega, ?_⟩, hmeas⟩
        rw [hfuel_eq] at hcur_eq
        simp only [followParent, show c.val < n.val by scalar_tac, ↓reduceIte] at hcur_eq
        rw [hc1_eq, hrp1_val, List.map_append, List.map_singleton, ← hrp1_val]
        exact hcur_eq
      · simp only [hi_lt, ↓reduceIte, WP.spec_ok]
        have hrp_eq : n.val - rp.val.length = 0 := by scalar_tac
        rw [hrp_eq] at hcur_eq
        simp only [followParent] at hcur_eq
        exact ⟨hrp_le, hcur_eq⟩
    · simp only [hc_lt, ↓reduceIte, WP.spec_ok]
      have hc_ge : n.val ≤ c.val := by scalar_tac
      cases hfl : n.val - rp.val.length with
      | zero =>
          rw [hfl] at hcur_eq
          simp only [followParent] at hcur_eq
          exact ⟨hrp_le, hcur_eq⟩
      | succ k =>
          rw [hfl] at hcur_eq
          simp only [followParent, show ¬ c.val < n.val by omega, ↓reduceIte] at hcur_eq
          exact ⟨hrp_le, hcur_eq⟩
  · exact ⟨hpref_le, rfl⟩

private theorem bidis_loop2_spec
    (rev_prefix path : alloc.vec.Vec Std.Usize) (i : Std.Usize)
    (hi_le : i.val ≤ rev_prefix.val.length)
    (hsum_max : path.val.length + i.val ≤ Usize.max) :
    bidis_csr_loop2 rev_prefix path i ⦃ res =>
      res.val.length = path.val.length + i.val ∧
      res.val.map (·.val) =
        path.val.map (·.val) ++ (rev_prefix.val.take i.val).reverse.map (·.val) ⦄ := by
  let target := path.val.map (·.val) ++ (rev_prefix.val.take i.val).reverse.map (·.val)
  let inv : (alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (p, j) =>
      j.val ≤ rev_prefix.val.length ∧
      p.val.length + j.val = path.val.length + i.val ∧
      p.val.map (·.val) ++ (rev_prefix.val.take j.val).reverse.map (·.val) = target
  let measure : (alloc.vec.Vec Std.Usize × Std.Usize) → Nat := fun (_, j) => j.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.length = path.val.length + i.val ∧ res.val.map (·.val) = target)
    (fun (p, j) => bidis_csr_loop2.body rev_prefix p j)
    (path, i)
  apply hloop
  · rintro ⟨p, j⟩ ⟨hj_le, hsum_eq, hcur_eq⟩
    unfold bidis_csr_loop2.body
    by_cases hj_pos : j > 0#usize
    · simp only [hj_pos, ↓reduceIte]
      have hsub : j - 1#usize ⦃ j1 => j1.val = j.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind hsub
      intro j1 hj1
      have hj_gt : 0 < j.val := hj_pos
      have hj1_lt : j1.val < rev_prefix.length := by
        change j1.val < rev_prefix.val.length; omega
      have hj1_lt_val : j1.val < rev_prefix.val.length := hj1_lt
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec rev_prefix j1 hj1_lt)
      intro x hx
      have hp_max : p.val.length < Usize.max := by omega
      apply WP.spec_bind (alloc.vec.Vec.push_spec p x hp_max)
      intro p1 hp1
      simp only [WP.spec_ok]
      have hp1_val : p1.val = p.val ++ [x] := hp1
      have hp1_len : p1.val.length = p.val.length + 1 := by
        rw [hp1_val, List.length_append, List.length_singleton]
      have hj_succ : j.val = j1.val + 1 := by omega
      have htake : rev_prefix.val.take j.val =
          rev_prefix.val.take j1.val ++ [rev_prefix.val[j1.val]] := by
        rw [hj_succ, List.take_succ_eq_append_getElem hj1_lt_val]
      have hmeas : measure (p1, j1) < measure (p, j) := by
        simp only [measure, hj1]; omega
      refine ⟨⟨by omega, by omega, ?_⟩, hmeas⟩
      rw [hp1_val, List.map_append, List.map_singleton, List.append_assoc, List.singleton_append]
      rw [htake, List.reverse_append, List.reverse_singleton, List.singleton_append,
        List.map_cons, ← hx] at hcur_eq
      exact hcur_eq
    · simp only [hj_pos, ↓reduceIte, WP.spec_ok]
      have hj0 : j.val = 0 := by scalar_tac
      rw [hj0] at hsum_eq hcur_eq
      simp only [List.take_zero, List.reverse_nil, List.map_nil, List.append_nil] at hcur_eq
      exact ⟨by omega, hcur_eq⟩
  · exact ⟨hi_le, rfl, rfl⟩

private theorem bidis_loop3_spec
    (n : Std.Usize) (bwd_parent : alloc.vec.Vec Std.Usize)
    (cur : Std.Usize) (path : alloc.vec.Vec Std.Usize)
    (hn_len : bwd_parent.val.length = n.val)
    (hpath_le : path.val.length ≤ n.val) :
    bidis_csr_loop3 n bwd_parent cur path ⦃ res =>
      res.val.map (·.val) =
        followParent (parentFn bwd_parent n.val) n.val
          (n.val - path.val.length) cur.val (path.val.map (·.val)) ⦄ := by
  let target := followParent (parentFn bwd_parent n.val) n.val
    (n.val - path.val.length) cur.val (path.val.map (·.val))
  let inv : (Std.Usize × alloc.vec.Vec Std.Usize) → Prop :=
    fun (c, p) =>
      p.val.length ≤ n.val ∧
      followParent (parentFn bwd_parent n.val) n.val
        (n.val - p.val.length) c.val (p.val.map (·.val)) = target
  let measure : (Std.Usize × alloc.vec.Vec Std.Usize) → Nat :=
    fun (_, p) => n.val - p.val.length
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.map (·.val) = target)
    (fun (c, p) => bidis_csr_loop3.body n bwd_parent c p)
    (cur, path)
  apply hloop
  · rintro ⟨c, p⟩ ⟨hp_le, hcur_eq⟩
    unfold bidis_csr_loop3.body
    by_cases hc_lt : c < n
    · simp only [hc_lt, ↓reduceIte]
      by_cases hi_lt : p.len < n
      · simp only [hi_lt, ↓reduceIte]
        have hp_lt : p.val.length < n.val := by scalar_tac
        have hp_max : p.val.length < Usize.max := by scalar_tac
        apply WP.spec_bind (alloc.vec.Vec.push_spec p c hp_max)
        intro p1 hp1
        simp only [alloc.vec.Vec.index_slice_index]
        have hc_bp : c.val < bwd_parent.length := by
          change c.val < bwd_parent.val.length
          rw [hn_len]; scalar_tac
        have hc_bp_val : c.val < bwd_parent.val.length := hc_bp
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec bwd_parent c hc_bp)
        intro c1 hc1
        simp only [WP.spec_ok]
        have hp1_val : p1.val = p.val ++ [c] := hp1
        have hp1_len : p1.val.length = p.val.length + 1 := by
          rw [hp1_val, List.length_append, List.length_singleton]
        have hc1_eq : c1.val = parentFn bwd_parent n.val c.val := by
          simp [parentFn, hc_bp_val, ← hc1]
        have hfuel_eq : n.val - p.val.length = (n.val - p1.val.length) + 1 := by omega
        have hmeas : measure (c1, p1) < measure (c, p) := by
          simp only [measure, hp1_len]; omega
        refine ⟨⟨by omega, ?_⟩, hmeas⟩
        rw [hfuel_eq] at hcur_eq
        simp only [followParent, show c.val < n.val by scalar_tac, ↓reduceIte] at hcur_eq
        rw [hc1_eq, hp1_val, List.map_append, List.map_singleton, ← hp1_val]
        exact hcur_eq
      · simp only [hi_lt, ↓reduceIte, WP.spec_ok]
        have hp_eq : n.val - p.val.length = 0 := by scalar_tac
        rw [hp_eq] at hcur_eq
        simp only [followParent] at hcur_eq
        exact hcur_eq
    · simp only [hc_lt, ↓reduceIte, WP.spec_ok]
      have hc_ge : n.val ≤ c.val := by scalar_tac
      cases hfl : n.val - p.val.length with
      | zero =>
          rw [hfl] at hcur_eq
          simp only [followParent] at hcur_eq
          exact hcur_eq
      | succ k =>
          rw [hfl] at hcur_eq
          simp only [followParent, show ¬ c.val < n.val by omega, ↓reduceIte] at hcur_eq
          exact hcur_eq
  · exact ⟨hpath_le, rfl⟩

/-! ### Top-Level Theorems for `bidis_csr` -/

/--
Total correctness and functional refinement of the Aeneas-extracted `bidis_csr` kernel
against the verified Lean `bidisCsr` specification.
-/
theorem bidis_csr_refines_spec
    (offsets edges rev_offsets rev_edges : Slice Std.Usize)
    (live : Slice Bool) (start target : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    bidis_csr offsets edges rev_offsets rev_edges live start target ⦃ res =>
      res.map (fun v => v.val.map (·.val)) =
        bidisCsr (slicesToCsr offsets edges live) (slicesToCsr rev_offsets rev_edges live)
          start.val target.val ⦄ := by
  unfold bidis_csr bidisCsr bidis
  let g := (slicesToCsr offsets edges live).toGraph
  have hnb : g.nodeBound = live.val.length := by simp [g, CsrGraph.toGraph, slicesToCsr]
  by_cases hs_ge : start ≥ live.len
  · simp only [hs_ge, ↓reduceIte, WP.spec_ok]
    have hs_ge_len : live.val.length ≤ start.val := by scalar_tac
    have hlive_s : (slicesToCsr offsets edges live).toGraph.live start.val = false := by
      simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hs_ge_len]
    simp [hlive_s]
  · simp only [hs_ge, ↓reduceIte]
    have hs_lt : start.val < live.val.length := by scalar_tac
    by_cases ht_ge : target ≥ live.len
    · simp only [ht_ge, ↓reduceIte, WP.spec_ok]
      have ht_ge_len : live.val.length ≤ target.val := by scalar_tac
      have hlive_t : (slicesToCsr offsets edges live).toGraph.live target.val = false := by
        simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, ht_ge_len]
      simp [hlive_t]
    · simp only [ht_ge, ↓reduceIte]
      have ht_lt : target.val < live.val.length := by scalar_tac
      apply WP.spec_bind (Slice.index_usize_spec live start hs_lt)
      intro bs hbs
      by_cases hbs_t : bs = true
      · simp only [hbs_t, ↓reduceIte]
        apply WP.spec_bind (Slice.index_usize_spec live target ht_lt)
        intro bt hbt
        by_cases hbt_t : bt = true
        · simp only [hbt_t, ↓reduceIte]
          have hlive_s : g.live start.val = true := by
            simp [g, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hs_lt, ← hbs, hbs_t]
          have hlive_t : g.live target.val = true := by
            simp [g, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, ht_lt, ← hbt, hbt_t]
          dsimp only [g] at hlive_s hlive_t
          simp only [hlive_s, hlive_t, Bool.not_true, Bool.or_self, Bool.false_eq_true, ↓reduceIte]
          by_cases hst : start = target
          · simp only [hst, ↓reduceIte]
            have hp_max : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
              simp; have := live.property; omega
            apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) target hp_max)
            intro path hpath
            simp only [WP.spec_ok]
            simp [hpath]
          · simp only [hst, ↓reduceIte]
            have hst_ne : start.val ≠ target.val := fun h => hst (UScalar.eq_of_val_eq h)
            simp only [hst_ne, ↓reduceIte]
            have hoff_sz : offsets.val.length = live.val.length + 1 := by
              simpa [slicesToCsr] using hc.1
            have hroff_sz : rev_offsets.val.length = live.val.length + 1 := by
              simpa [slicesToCsr] using hcRev.1
            by_cases hoff_le : offsets.len ≤ live.len
            · exfalso; scalar_tac
            · simp only [hoff_le, ↓reduceIte]
              by_cases hroff_le : rev_offsets.len ≤ live.len
              · exfalso; scalar_tac
              · simp only [hroff_le, ↓reduceIte]
                have hoff_lt : live.len.val < offsets.val.length := by scalar_tac
                have hroff_lt : live.len.val < rev_offsets.val.length := by scalar_tac
                have hfv_spec : alloc.vec.from_elem core.clone.CloneBool false live.len ⦃ fv =>
                    fv.val = List.replicate live.val.length false ⦄ := by
                  step; simp_all
                apply WP.spec_bind hfv_spec
                intro fv hfv
                have hfp_spec : alloc.vec.from_elem core.clone.CloneUsize live.len live.len ⦃ fp =>
                    fp.val = List.replicate live.val.length live.len ⦄ := by
                  step; simp_all
                apply WP.spec_bind hfp_spec
                intro fp hfp
                have hs_fv : start.val < fv.length := by
                  change start.val < fv.val.length
                  rw [hfv, List.length_replicate]; exact hs_lt
                have hs_fv_val : start.val < fv.val.length := hs_fv
                simp only [alloc.vec.Vec.index_mut_slice_index]
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec fv start hs_fv)
                rintro ⟨_, back_fv⟩ ⟨_, hback_fv⟩
                have ht_fv : target.val < fv.length := by
                  change target.val < fv.val.length
                  rw [hfv, List.length_replicate]; exact ht_lt
                have ht_fv_val : target.val < fv.val.length := ht_fv
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec fv target ht_fv)
                rintro ⟨_, back_bv⟩ ⟨_, hback_bv⟩
                have hlen_max : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
                  simp; have := live.property; omega
                apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) start hlen_max)
                intro fq hfq
                apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) target hlen_max)
                intro bq hbq
                let bv := back_bv true
                let fv1 := back_fv true
                have hfv1_val : fv1.val = (List.replicate live.val.length false).set start.val true := by
                  simp [fv1, hback_fv, alloc.vec.Vec.set_val_eq, hfv]
                have hbv_val : bv.val = (List.replicate live.val.length false).set target.val true := by
                  simp [bv, hback_bv, alloc.vec.Vec.set_val_eq, hfv]
                have hfq_val : fq.val = [start] := by simp [hfq]
                have hbq_val : bq.val = [target] := by simp [hbq]
                have hsideF : BidisSideInv live fv1 fp fq := by
                  refine ⟨by rw [hfv1_val, List.length_set, List.length_replicate],
                          by rw [hfp, List.length_replicate],
                          ?_, ?_⟩
                  · rw [hfq_val, List.length_singleton, hfv1_val,
                      countTrue_set_true_of_false _ start.val (by rw [List.length_replicate]; exact hs_lt)
                        (by simp [List.getElem_replicate]),
                      countTrue_replicate_false]
                  · intro x hx; rw [hfq_val, List.mem_singleton] at hx; subst hx; exact hs_lt
                have hsideB : BidisSideInv live bv fp bq := by
                  refine ⟨by rw [hbv_val, List.length_set, List.length_replicate],
                          by rw [hfp, List.length_replicate],
                          ?_, ?_⟩
                  · rw [hbq_val, List.length_singleton, hbv_val,
                      countTrue_set_true_of_false _ target.val (by rw [List.length_replicate]; exact ht_lt)
                        (by simp [List.getElem_replicate]),
                      countTrue_replicate_false]
                  · intro x hx; rw [hbq_val, List.mem_singleton] at hx; subst hx; exact ht_lt
                apply WP.spec_bind
                  (bidis_loop0_spec offsets edges rev_offsets rev_edges live live.len
                    fv1 bv fp fp fq bq 0#usize 0#usize live.len
                    rfl hoff_lt hroff_lt hc hcRev hsideF hsideB (by simp) (by simp) rfl)
                rintro ⟨fp1, bp1, meet⟩ ⟨hfp1_len, hbp1_len, hmeet_le, hloop0_eq⟩
                dsimp only at hloop0_eq
                have hfv1_fun : visitedFn fv1 = fun x => x == start.val := by
                  funext x
                  have := visitedFn_set_eq hs_fv_val x
                  rw [show fv1 = back_fv true from rfl, hback_fv, this]
                  by_cases hx : x = start.val
                  · subst hx; simp
                  · simp [hx, visitedFn, hfv, List.getElem_replicate]
                have hbv_fun : visitedFn bv = fun x => x == target.val := by
                  funext x
                  have := visitedFn_set_eq ht_fv_val x
                  rw [show bv = back_bv true from rfl, hback_bv, this]
                  by_cases hx : x = target.val
                  · subst hx; simp
                  · simp [hx, visitedFn, hfv, List.getElem_replicate]
                have hfp_fun : parentFn fp live.val.length = fun _ => g.nodeBound := by
                  funext x; rw [hnb]; exact parentFn_replicate live.len rfl hfp x
                have hsub0 : live.val.length - (0#usize).val =
                    (slicesToCsr offsets edges live).toGraph.nodeBound := by
                  simp [slicesToCsr, CsrGraph.toGraph, show (0#usize).val = 0 from rfl]
                have hfq_drop : List.map (fun x => x.val) (List.drop (0#usize).val fq.val) = [start.val] := by
                  rw [hfq_val]; rfl
                have hbq_drop : List.map (fun x => x.val) (List.drop (0#usize).val bq.val) = [target.val] := by
                  rw [hbq_val]; rfl
                have hfp_fun' : parentFn fp live.val.length =
                    fun _ => (slicesToCsr offsets edges live).toGraph.nodeBound := by
                  simpa [g] using hfp_fun
                have hloop_match : bidisLoop (slicesToCsr offsets edges live).toGraph
                    (slicesToCsr rev_offsets rev_edges live).toGraph
                    (live.val.length - (0#usize).val) (visitedFn fv1) (visitedFn bv)
                    (parentFn fp live.val.length) (parentFn fp live.val.length)
                    (List.map (fun x => x.val) (List.drop (0#usize).val fq.val))
                    (List.map (fun x => x.val) (List.drop (0#usize).val bq.val)) =
                    bidisLoop (slicesToCsr offsets edges live).toGraph (slicesToCsr rev_offsets rev_edges live).toGraph
                      (slicesToCsr offsets edges live).toGraph.nodeBound
                      (fun x => x == start.val) (fun x => x == target.val)
                      (fun _ => (slicesToCsr offsets edges live).toGraph.nodeBound)
                      (fun _ => (slicesToCsr offsets edges live).toGraph.nodeBound) [start.val] [target.val] := by
                  rw [hsub0, hfv1_fun, hbv_fun, hfp_fun', hfq_drop, hbq_drop]
                rw [hloop_match] at hloop0_eq
                change (if meet = live.len then ok none else do
                  let rev_prefix ← bidis_csr_loop1 live.len fp1 (alloc.vec.Vec.new Std.Usize) meet
                  let path ← bidis_csr_loop2 rev_prefix (alloc.vec.Vec.new Std.Usize) rev_prefix.len
                  let cur ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Std.Usize) bp1 meet
                  let path ← bidis_csr_loop3 live.len bp1 cur path
                  ok (some path)) ⦃ _ ⦄
                by_cases hmeet_eq : meet = live.len
                · simp only [hmeet_eq, ↓reduceIte, WP.spec_ok]
                  have hmeet_val : meet.val = live.val.length := by rw [hmeet_eq]; rfl
                  simp only [hmeet_val, ↓reduceIte] at hloop0_eq
                  rw [← hloop0_eq]
                  rfl
                · simp only [hmeet_eq, ↓reduceIte]
                  dsimp only at hfp1_len hbp1_len hmeet_le
                  have hmeet_lt : meet.val < live.val.length := by
                    have hne : meet.val ≠ live.val.length := fun h =>
                      hmeet_eq (UScalar.eq_of_val_eq (by simpa using h))
                    omega
                  simp only [show meet.val ≠ live.val.length by omega, ↓reduceIte] at hloop0_eq
                  rw [← hloop0_eq]
                  dsimp only
                  apply WP.spec_bind
                    (bidis_loop1_spec live.len fp1 (alloc.vec.Vec.new Std.Usize) meet
                      (by simp [hfp1_len]) (by simp))
                  rintro rev_prefix ⟨hrev_le, hrev_eq⟩
                  have hnew_len : (alloc.vec.Vec.new Std.Usize).val.length = 0 := rfl
                  have hnew_map : (alloc.vec.Vec.new Std.Usize).val.map (·.val) = [] := rfl
                  rw [hnew_len, Nat.sub_zero, hnew_map] at hrev_eq
                  apply WP.spec_bind
                    (bidis_loop2_spec rev_prefix (alloc.vec.Vec.new Std.Usize) rev_prefix.len
                      (by simp) (by simp))
                  rintro path ⟨hpath_len, hpath_eq⟩
                  rw [hnew_len, Nat.zero_add] at hpath_len
                  rw [hnew_map, List.nil_append] at hpath_eq
                  have hpath_len' : path.val.length = rev_prefix.val.length := by simpa using hpath_len
                  simp only [alloc.vec.Vec.index_slice_index]
                  have hmeet_bp : meet.val < bp1.length := by
                    change meet.val < bp1.val.length
                    rw [hbp1_len]; exact hmeet_lt
                  have hmeet_bp_val : meet.val < bp1.val.length := hmeet_bp
                  apply WP.spec_bind (alloc.vec.Vec.index_usize_spec bp1 meet hmeet_bp)
                  intro cur hcur
                  apply WP.spec_bind
                    (bidis_loop3_spec live.len bp1 cur path
                      (by simp [hbp1_len]) (by omega))
                  intro path1 hpath1
                  simp only [WP.spec_ok, Option.map_some, Option.some.injEq]
                  rw [hpath1, hnb]
                  have hrev_eq' : List.map (fun x => x.val) rev_prefix.val =
                      followParent (parentFn fp1 live.val.length) live.val.length
                        live.val.length meet.val [] := by
                    simpa [Slice.len_val] using hrev_eq
                  have hpath_rev : path.val.map (·.val) =
                      (followParent (parentFn fp1 live.val.length) live.val.length
                        live.val.length meet.val []).reverse := by
                    have hpath_eq' : List.map (fun x => x.val) path.val =
                        (List.map (fun x => x.val) rev_prefix.val).reverse := by
                      simpa [alloc.vec.Vec.len_val, List.map_reverse] using hpath_eq
                    rw [hpath_eq', hrev_eq']
                  have hcur_eq : cur.val = parentFn bp1 live.val.length meet.val := by
                    simp [parentFn, hmeet_bp_val, ← hcur]
                  have hrev_len_eq : rev_prefix.val.length =
                      (followParent (parentFn fp1 live.val.length) live.val.length
                        live.val.length meet.val []).reverse.length := by
                    rw [List.length_reverse, ← hrev_eq', List.length_map]
                  rw [hpath_rev, hcur_eq, hpath_len', hrev_len_eq]
                  rfl
        · have hbt_f : bt = false := Bool.eq_false_iff.mpr hbt_t
          simp only [hbt_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
          have hlive_t : (slicesToCsr offsets edges live).toGraph.live target.val = false := by
            simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, ht_lt, ← hbt, hbt_f]
          simp [hlive_t]
      · have hbs_f : bs = false := Bool.eq_false_iff.mpr hbs_t
        simp only [hbs_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
        have hlive_s : (slicesToCsr offsets edges live).toGraph.live start.val = false := by
          simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hs_lt, ← hbs, hbs_f]
        simp [hlive_s]

/-- Total correctness (panic freedom and termination) of the extracted `bidis_csr` kernel. -/
theorem bidis_csr_total
    (offsets edges rev_offsets rev_edges : Slice Std.Usize)
    (live : Slice Bool) (start target : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    bidis_csr offsets edges rev_offsets rev_edges live start target ⦃ _ => True ⦄ :=
  WP.spec_mono (bidis_csr_refines_spec offsets edges rev_offsets rev_edges live start target hc hcRev)
    (fun _ _ => trivial)

/-- Every path returned by the extracted `bidis_csr` kernel is a valid directed path from `start` to `target`. -/
theorem bidis_csr_some_valid_path
    (offsets edges rev_offsets rev_edges : Slice Std.Usize)
    (live : Slice Bool) (start target : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    bidis_csr offsets edges rev_offsets rev_edges live start target ⦃ res =>
      ∀ path, res = some path →
        (slicesToCsr offsets edges live).toGraph.ValidPath (path.val.map (·.val)) ∧
        (path.val.map (·.val)).head? = some start.val ∧
        (path.val.map (·.val)).getLast? = some target.val ⦄ := by
  refine WP.spec_mono (bidis_csr_refines_spec offsets edges rev_offsets rev_edges live start target hc hcRev) ?_
  intro res hres path hp
  subst hp
  simp only [Option.map_some] at hres
  exact bidisCsr_some_valid_path hc hcRev ht hres.symm

/-- Every path returned by the extracted `bidis_csr` kernel is an unweighted shortest path (`MinDist`). -/
theorem bidis_csr_some_shortest
    (offsets edges rev_offsets rev_edges : Slice Std.Usize)
    (live : Slice Bool) (start target : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    bidis_csr offsets edges rev_offsets rev_edges live start target ⦃ res =>
      ∀ path, res = some path →
        (slicesToCsr offsets edges live).toGraph.MinDist start.val target.val (path.val.length - 1) ⦄ := by
  refine WP.spec_mono (bidis_csr_refines_spec offsets edges rev_offsets rev_edges live start target hc hcRev) ?_
  intro res hres path hp
  subst hp
  simp only [Option.map_some] at hres
  have hmin := bidisCsr_some_shortest hc hcRev ht hres.symm
  simpa [List.length_map] using hmin

/-- The extracted `bidis_csr` kernel returns `some` if and only if `target` is reachable from `start`. -/
theorem bidis_csr_isSome_iff_reachable
    (offsets edges rev_offsets rev_edges : Slice Std.Usize)
    (live : Slice Bool) (start target : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    bidis_csr offsets edges rev_offsets rev_edges live start target ⦃ res =>
      res.isSome ↔ (slicesToCsr offsets edges live).toGraph.Reachable start.val target.val ⦄ := by
  refine WP.spec_mono (bidis_csr_refines_spec offsets edges rev_offsets rev_edges live start target hc hcRev) ?_
  intro res hres
  have hiff := bidisCsr_isSome_iff_reachable hc hcRev ht (start := start.val) (target := target.val)
  rw [← hres] at hiff
  simpa [Option.isSome_map] using hiff

end GraphinaVerification

end
