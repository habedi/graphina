module

public import Aeneas
public import BfsCsr
public import GraphinaVerification.Bfs

@[expose] public section

namespace GraphinaVerification

open Aeneas Aeneas.Std Result ControlFlow
open GraphinaBfsCsr.traversal.algorithms

/-! ### Bridges between Aeneas `Slice`/`Vec` and `CsrGraph` -/

private def edgesOnlyCsr (edges : Slice Std.Usize) (live : Slice Bool) : CsrGraph where
  offsets := #[]
  edges := (edges.val.map (·.val)).toArray
  live := live.val.toArray

/-- Convert Aeneas slices `(offsets, edges, live)` into a `CsrGraph`. -/
def slicesToCsr (offsets edges : Slice Std.Usize) (live : Slice Bool) : CsrGraph where
  offsets := (offsets.val.map (·.val)).toArray
  edges := (edges.val.map (·.val)).toArray
  live := live.val.toArray

/-- Interpret a `Vec Bool` as a `Nat → Bool` visited predicate. -/
def visitedFn (visited : alloc.vec.Vec Bool) (x : Nat) : Bool :=
  if h : x < visited.val.length then visited.val[x] else false

/-- Count `true` entries in a `List Bool`. -/
def countTrue (bs : List Bool) : Nat :=
  bs.countP id

private theorem countTrue_replicate_false (n : Nat) :
    countTrue (List.replicate n false) = 0 := by
  induction n with
  | zero => simp [countTrue]
  | succ n ih => simp [countTrue, List.replicate_succ]

private theorem countTrue_le_length (bs : List Bool) :
    countTrue bs ≤ bs.length := by
  simp [countTrue, List.countP_le_length]

private theorem countTrue_set_true_of_false :
    ∀ (bs : List Bool) (i : Nat) (hi : i < bs.length),
      bs[i] = false → countTrue (bs.set i true) = countTrue bs + 1 := by
  intro bs
  induction bs with
  | nil =>
      intro i hi
      simp at hi
  | cons b rest ih =>
      intro i hi hfalse
      cases i with
      | zero =>
          simp only [List.getElem_cons_zero] at hfalse
          subst hfalse
          simp [countTrue, List.set_cons_zero]
      | succ i =>
          simp only [List.getElem_cons_succ] at hfalse
          simp only [countTrue, List.set_cons_succ, List.countP_cons]
          have ih' := ih i (by simpa using hi) hfalse
          simp only [countTrue] at ih'
          cases b <;> simp <;> omega

private theorem visitedFn_set_eq {visited : alloc.vec.Vec Bool} {i : Std.Usize}
    (hi : i.val < visited.val.length) :
    ∀ x, visitedFn (visited.set i true) x =
      if x = i.val then true else visitedFn visited x := by
  intro x
  simp only [visitedFn, alloc.vec.Vec.set_val_eq, List.length_set]
  split
  · rename_i hx
    by_cases hxi : x = i.val
    · subst hxi
      simp [List.getElem_set_self]
    · simp [hxi, List.getElem_set_ne (Ne.symm hxi)]
  · rename_i hnx
    have hne : x ≠ i.val := by omega
    simp [hne]

private theorem enqueueNeighbors_singleton (g : Graph) (v : Nat) (vis : Nat → Bool) :
    enqueueNeighbors g [v] vis [] =
      if g.live v && !vis v then (fun x => if x = v then true else vis x, [v])
      else (vis, []) := by
  simp only [enqueueNeighbors, List.nil_append]

private theorem sliceList_succ_of_lt {xs : _root_.Array Nat} {idx hi : Nat}
    (h1 : idx < hi) (h2 : idx < xs.size) :
    sliceList xs idx hi = xs[idx] :: sliceList xs (idx + 1) hi := by
  simp only [sliceList]
  have hdiff : hi - idx = (hi - (idx + 1)) + 1 := by omega
  rw [hdiff]
  simp [sliceListAux, h2]

private theorem sliceList_empty_of_le {xs : _root_.Array Nat} {idx hi : Nat}
    (h : hi ≤ idx) :
    sliceList xs idx hi = [] := by
  simp [sliceList, Nat.sub_eq_zero_of_le h, sliceListAux]

private theorem sliceList_to_graph_neighbors {offsets edges : Slice Std.Usize}
    {live : Slice Bool} {u : Nat}
    (hu1 : u + 1 < offsets.val.length)
    (hle : offsets.val[u + 1].val ≤ edges.val.length) :
    sliceList (slicesToCsr offsets edges live).edges
      offsets.val[u].val (min offsets.val[u + 1].val edges.val.length) =
    (slicesToCsr offsets edges live).toGraph.neighbors u := by
  have hmin : min offsets.val[u + 1].val edges.val.length = offsets.val[u + 1].val :=
    Nat.min_eq_left hle
  rw [hmin]
  simp [CsrGraph.toGraph, CsrGraph.neighborsFn, slicesToCsr, hu1]

/-! ### Inner Loop Specification (`bfs_csr_loop0_loop0`) -/

private structure InnerInv (live : Slice Bool) (visited : alloc.vec.Vec Bool)
    (order : alloc.vec.Vec Std.Usize) : Prop where
  vis_len : visited.val.length = live.val.length
  ord_count : order.val.length = countTrue visited.val
  ord_live : ∀ x ∈ order.val, x.val < live.val.length ∧ live.val[x.val]! = true
  ord_nodup : order.val.Nodup
  vis_iff : ∀ x, visitedFn visited x = true ↔ ∃ y ∈ order.val, y.val = x

private theorem inner_step_preserves {live : Slice Bool} {visited : alloc.vec.Vec Bool}
    {order ord2 : alloc.vec.Vec Std.Usize} {v : Std.Usize}
    (hinv : InnerInv live visited order)
    (hv_lt : v.val < live.val.length)
    (hv_live : live.val[v.val] = true)
    (hv_false : visited.val[v.val]'(by rw [hinv.vis_len]; exact hv_lt) = false)
    (hord2 : ord2.val = order.val ++ [v]) :
    InnerInv live (visited.set v true) ord2 := by
  have hv_vis : v.val < visited.val.length := by rw [hinv.vis_len]; exact hv_lt
  have hv_not_mem : v ∉ order.val := by
    intro hmem
    have hvis : visitedFn visited v.val = true := (hinv.vis_iff v.val).mpr ⟨v, hmem, rfl⟩
    simp [visitedFn, hv_vis, hv_false] at hvis
  refine ⟨?_, ?_, ?_, ?_, ?_⟩
  · simp [hinv.vis_len]
  · simp [hord2, hinv.ord_count, countTrue_set_true_of_false visited.val v.val hv_vis hv_false]
  · intro x hx
    rw [hord2] at hx
    rcases List.mem_append.mp hx with hx | hxs
    · exact hinv.ord_live x hx
    · simp only [List.mem_singleton] at hxs
      subst hxs
      exact ⟨hv_lt, by simp [hv_lt, hv_live]⟩
  · rw [hord2]
    exact List.nodup_append.mpr ⟨hinv.ord_nodup, List.nodup_singleton v,
      fun a ha b hb hab => by simp at hb; subst hb hab; exact hv_not_mem ha⟩
  · intro x
    rw [visitedFn_set_eq hv_vis, hord2]
    constructor
    · intro hx
      split at hx
      · rename_i hxeq
        subst hxeq
        exact ⟨v, by simp, rfl⟩
      · rcases (hinv.vis_iff x).mp hx with ⟨y, hy, rfl⟩
        exact ⟨y, by simp [hy], rfl⟩
    · rintro ⟨y, hy, rfl⟩
      rcases List.mem_append.mp hy with hy | hys
      · split
        · rfl
        · exact (hinv.vis_iff y.val).mpr ⟨y, hy, rfl⟩
      · simp only [List.mem_singleton] at hys
        subst hys
        simp

private theorem bfs_csr_loop0_loop0_spec
    (edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (visited : alloc.vec.Vec Bool) (order : alloc.vec.Vec Std.Usize)
    (end_e idx : Std.Usize)
    (hinv : InnerInv live visited order) :
    bfs_csr_loop0_loop0 edges live n visited order end_e idx ⦃ res =>
      InnerInv live res.1 res.2 ∧
      let c := edgesOnlyCsr edges live
      let enq := enqueueNeighbors c.toGraph
        (sliceList c.edges idx.val (min end_e.val edges.val.length))
        (visitedFn visited) []
      (∀ x, visitedFn res.1 x = enq.1 x) ∧
      res.2.val.map (·.val) = order.val.map (·.val) ++ enq.2 ⦄ := by
  have henq_acc : ∀ (g : Graph) (nbrs : List Nat) (vis : Nat → Bool) (acc : List Nat),
      let r1 := enqueueNeighbors g nbrs vis acc
      let r0 := enqueueNeighbors g nbrs vis []
      r1.1 = r0.1 ∧ r1.2 = acc ++ r0.2 := by
    intro g nbrs
    induction nbrs with
    | nil =>
        intro vis acc
        simp [enqueueNeighbors]
    | cons a rest ih =>
        intro vis acc
        simp only [enqueueNeighbors]
        split
        · have ih1 := ih (fun x => if x = a then true else vis x) (acc ++ [a])
          have ih0 := ih (fun x => if x = a then true else vis x) [a]
          simp only [List.nil_append] at ih1 ih0 ⊢
          exact ⟨by rw [ih1.1, ih0.1], by rw [ih1.2, ih0.2, List.append_assoc]⟩
        · exact ih vis acc
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (vis, ord, i) =>
      InnerInv live vis ord ∧
      let c := edgesOnlyCsr edges live
      let enq_rem := enqueueNeighbors c.toGraph
        (sliceList c.edges i.val (min end_e.val edges.val.length))
        (visitedFn vis) []
      let enq_all := enqueueNeighbors c.toGraph
        (sliceList c.edges idx.val (min end_e.val edges.val.length))
        (visitedFn visited) []
      (∀ x, enq_rem.1 x = enq_all.1 x) ∧
      ord.val.map (·.val) ++ enq_rem.2 = order.val.map (·.val) ++ enq_all.2
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, i) => edges.val.length - i.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      InnerInv live res.1 res.2 ∧
      let c := edgesOnlyCsr edges live
      let enq := enqueueNeighbors c.toGraph
        (sliceList c.edges idx.val (min end_e.val edges.val.length))
        (visitedFn visited) []
      (∀ x, visitedFn res.1 x = enq.1 x) ∧
      res.2.val.map (·.val) = order.val.map (·.val) ++ enq.2)
    (fun (vis, ord, i) => bfs_csr_loop0_loop0.body edges live n end_e vis ord i)
    (visited, order, idx)
  apply hloop
  · rintro ⟨vis, ord, i⟩ ⟨hi_inv, hi_vis, hi_ord⟩
    unfold bfs_csr_loop0_loop0.body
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
        have hslice : sliceList (edgesOnlyCsr edges live).edges
            i.val (min end_e.val edges.val.length) =
            (edges.val[i.val]).val ::
              sliceList (edgesOnlyCsr edges live).edges
                (i.val + 1) (min end_e.val edges.val.length) := by
          have hsz : i.val < (edgesOnlyCsr edges live).edges.size := by
            simp [edgesOnlyCsr, hi_lt_edges]
          have heq := sliceList_succ_of_lt hi_lt_min hsz
          simpa [edgesOnlyCsr, hi_lt_edges] using heq
        apply WP.spec_bind (Slice.index_usize_spec edges i hi_lt_edges)
        intro v hv
        subst hv
        set v := edges.val[i.val]
        have hi1_bnd : i.val + 1 ≤ Usize.max := by
          have hmax : edges.val.length ≤ Usize.max := edges.property
          omega
        have hbranch :
            (if v < n then
              do
                let b ← Slice.index_usize live v
                if b then
                  let b1 ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) vis v
                  if b1 then ok (vis, ord)
                  else
                    let (_, index_mut_back) ← alloc.vec.Vec.index_mut
                      (core.slice.index.SliceIndexUsizeSlice Bool) vis v
                    let ord2 ← alloc.vec.Vec.push ord v
                    let vis2 := index_mut_back true
                    ok (vis2, ord2)
                else ok (vis, ord)
            else ok (vis, ord)) ⦃ p =>
              InnerInv live p.1 p.2 ∧
              let g := (edgesOnlyCsr edges live).toGraph
              let step_res := enqueueNeighbors g [v.val] (visitedFn vis) []
              (∀ x, visitedFn p.1 x = step_res.1 x) ∧
              p.2.val.map (·.val) = ord.val.map (·.val) ++ step_res.2 ⦄ := by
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
              simp only [alloc.vec.Vec.index_slice_index]
              have hv_vis_len : v.val < vis.length := by
                change v.val < vis.val.length
                rw [hi_inv.vis_len]
                exact hv_lt
              apply WP.spec_bind (alloc.vec.Vec.index_usize_spec vis v hv_vis_len)
              intro b1 hb1
              subst hb1
              have hv_vis_val : v.val < vis.val.length := hv_vis_len
              by_cases hbvis : vis.val[v.val]'hv_vis_val = true
              · simp only [hbvis, ↓reduceIte, WP.spec_ok]
                have hgl : (edgesOnlyCsr edges live).toGraph.live v.val = true := by
                  simp [CsrGraph.toGraph, CsrGraph.liveFn, edgesOnlyCsr, hv_lt, hblive]
                have hvfn : visitedFn vis v.val = true := by
                  simp [visitedFn, hv_vis_val, hbvis]
                refine ⟨hi_inv, ?_, ?_⟩
                · intro x; rw [enqueueNeighbors_singleton, hgl, hvfn]; simp
                · rw [enqueueNeighbors_singleton, hgl, hvfn]; simp
              · have hbvis_f : vis.val[v.val]'hv_vis_val = false :=
                  Bool.eq_false_iff.mpr hbvis
                simp only [hbvis_f, Bool.false_eq_true, ↓reduceIte]
                simp only [alloc.vec.Vec.index_mut_slice_index]
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec vis v hv_vis_len)
                rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
                have hpush_len : ord.val.length < Usize.max := by
                  have hct := countTrue_set_true_of_false vis.val v.val hv_vis_val hbvis_f
                  have hle := countTrue_le_length (vis.val.set v.val true)
                  simp only [List.length_set] at hle
                  have hlive_max : live.val.length ≤ Usize.max := live.property
                  have hvis_l : vis.val.length = live.val.length := hi_inv.vis_len
                  have hord_c : ord.val.length = countTrue vis.val := hi_inv.ord_count
                  omega
                apply WP.spec_bind (alloc.vec.Vec.push_spec ord v hpush_len)
                intro ord2 hord2
                simp only [WP.spec_ok]
                have hinv_new := inner_step_preserves hi_inv hv_lt hblive hbvis_f hord2
                have hgl : (edgesOnlyCsr edges live).toGraph.live v.val = true := by
                  simp [CsrGraph.toGraph, CsrGraph.liveFn, edgesOnlyCsr, hv_lt, hblive]
                have hvfn : visitedFn vis v.val = false := by
                  simp [visitedFn, hv_vis_val, hbvis_f]
                refine ⟨hinv_new, ?_, ?_⟩
                · intro x
                  rw [visitedFn_set_eq hv_vis_val, enqueueNeighbors_singleton, hgl, hvfn]
                  simp
                · rw [hord2, List.map_append, List.map_cons, List.map_nil, enqueueNeighbors_singleton, hgl, hvfn]
                  simp
            · have hblive_f : live.val[v.val] = false :=
                Bool.eq_false_iff.mpr hblive
              simp only [hblive_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
              have hgl : (edgesOnlyCsr edges live).toGraph.live v.val = false := by
                simp [CsrGraph.toGraph, CsrGraph.liveFn, edgesOnlyCsr, hv_lt, hblive_f]
              refine ⟨hi_inv, ?_, ?_⟩
              · intro x; rw [enqueueNeighbors_singleton]; simp [hgl]
              · rw [enqueueNeighbors_singleton]; simp [hgl]
          · simp only [hvn, ↓reduceIte, WP.spec_ok]
            have hv_ge : live.val.length ≤ v.val := by
              have : ¬ v.val < n.val := hvn
              omega
            have hgl : (edgesOnlyCsr edges live).toGraph.live v.val = false := by
              simp [CsrGraph.toGraph, CsrGraph.liveFn, edgesOnlyCsr]
              intro hlt; omega
            refine ⟨hi_inv, ?_, ?_⟩
            · intro x; rw [enqueueNeighbors_singleton]; simp [hgl]
            · rw [enqueueNeighbors_singleton]; simp [hgl]
        apply WP.spec_bind hbranch
        rintro ⟨vis1, ord1⟩ ⟨hinv1, hvis1, hord1⟩
        have hadd : i + 1#usize ⦃ i1 => i1.val = i.val + 1 ⦄ := by
          step; omega
        apply WP.spec_bind hadd
        intro idx1 hidx1
        simp only [WP.spec_ok]
        refine ⟨⟨hinv1, ?_, ?_⟩, ?_⟩
        · intro x
          rw [← hi_vis x, hslice]
          simp only [enqueueNeighbors]
          by_cases hcond : ((edgesOnlyCsr edges live).toGraph.live v.val &&
              !visitedFn vis v.val) = true
          · simp only [hcond, ↓reduceIte]
            have hstep' : (fun x => if x = v.val then true else visitedFn vis x) = visitedFn vis1 := by
              funext y
              have hy := (hvis1 y).symm
              simp only [enqueueNeighbors, hcond, ↓reduceIte] at hy
              exact hy
            rw [hstep', hidx1, List.nil_append]
            have he := henq_acc (edgesOnlyCsr edges live).toGraph
              (sliceList (edgesOnlyCsr edges live).edges (i.val + 1)
                (min end_e.val edges.val.length))
              (visitedFn vis1) [v.val]
            rw [he.1]
          · have hcond_f : ((edgesOnlyCsr edges live).toGraph.live v.val &&
                !visitedFn vis v.val) = false :=
              Bool.eq_false_iff.mpr hcond
            simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
            have hstep' : visitedFn vis = visitedFn vis1 := by
              funext y
              have hy := (hvis1 y).symm
              rw [enqueueNeighbors_singleton] at hy
              simp only [hcond_f, Bool.false_eq_true, ↓reduceIte] at hy
              exact hy
            rw [hstep', hidx1]
        · rw [← hi_ord, hslice, hord1, hidx1]
          simp only [enqueueNeighbors]
          by_cases hcond : ((edgesOnlyCsr edges live).toGraph.live v.val &&
              !visitedFn vis v.val) = true
          · simp only [hcond, ↓reduceIte, List.nil_append]
            have hstep' : (fun x => if x = v.val then true else visitedFn vis x) = visitedFn vis1 := by
              funext y
              have hy := (hvis1 y).symm
              rw [enqueueNeighbors_singleton] at hy
              simp only [hcond, ↓reduceIte] at hy
              exact hy
            have he := henq_acc (edgesOnlyCsr edges live).toGraph
              (sliceList (edgesOnlyCsr edges live).edges (i.val + 1)
                (min end_e.val edges.val.length))
              (visitedFn vis1) [v.val]
            rw [hstep', he.2, List.append_assoc]
          · have hcond_f : ((edgesOnlyCsr edges live).toGraph.live v.val &&
                !visitedFn vis v.val) = false :=
              Bool.eq_false_iff.mpr hcond
            simp only [hcond_f, Bool.false_eq_true, ↓reduceIte]
            have hstep' : visitedFn vis = visitedFn vis1 := by
              funext y
              have hy := (hvis1 y).symm
              rw [enqueueNeighbors_singleton] at hy
              simp only [hcond_f, Bool.false_eq_true, ↓reduceIte] at hy
              exact hy
            rw [hstep', List.append_nil]
        · simp only [measure]; omega
      · simp only [h2, ↓reduceIte, WP.spec_ok]
        have hi_ge : edges.val.length ≤ i.val := by
          have : ¬ i.val < (Slice.len edges).val := h2
          omega
        have hslice : sliceList (edgesOnlyCsr edges live).edges
            i.val (min end_e.val edges.val.length) = [] :=
          sliceList_empty_of_le (Nat.le_trans (Nat.min_le_right _ _) hi_ge)
        refine ⟨hi_inv, ?_, ?_⟩
        · intro x
          rw [← hi_vis x, hslice]
          simp only [enqueueNeighbors]
        · rw [← hi_ord, hslice]
          simp only [enqueueNeighbors, List.append_nil]
    · simp only [h1, ↓reduceIte, WP.spec_ok]
      have hi_ge : end_e.val ≤ i.val := by
        have : ¬ i.val < end_e.val := h1
        omega
      have hslice : sliceList (edgesOnlyCsr edges live).edges
          i.val (min end_e.val edges.val.length) = [] :=
        sliceList_empty_of_le (Nat.le_trans (Nat.min_le_left _ _) hi_ge)
      refine ⟨hi_inv, ?_, ?_⟩
      · intro x
        rw [← hi_vis x, hslice]
        simp only [enqueueNeighbors]
      · rw [← hi_ord, hslice]
        simp only [enqueueNeighbors, List.append_nil]
  · refine ⟨hinv, ?_, ?_⟩
    · intro x; rfl
    · rfl

/-! ### Outer Loop Specification (`bfs_csr_loop0`) -/

private structure OuterInv (live : Slice Bool) (visited : alloc.vec.Vec Bool)
    (order : alloc.vec.Vec Std.Usize) (head : Std.Usize) : Prop where
  inner : InnerInv live visited order
  head_le : head.val ≤ order.val.length

private theorem bfs_csr_loop0_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (visited : alloc.vec.Vec Bool) (order : alloc.vec.Vec Std.Usize) (head : Std.Usize)
    (hinv : OuterInv live visited order head) :
    bfs_csr_loop0 offsets edges live n visited order head ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (vis, ord, hd) => OuterInv live vis ord hd
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, hd) => live.val.length - hd.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup)
    (fun (vis, ord, hd) => bfs_csr_loop0.body offsets edges live n vis ord hd)
    (visited, order, head)
  apply hloop
  · rintro ⟨vis, ord, hd⟩ hcur
    unfold bfs_csr_loop0.body
    by_cases hlt : hd < alloc.vec.Vec.len ord
    · simp only [hlt, ↓reduceIte]
      have hhd_lt : hd.val < ord.val.length := hlt
      have hord_le : ord.val.length ≤ live.val.length := by
        rw [hcur.inner.ord_count, ← hcur.inner.vis_len]
        exact countTrue_le_length vis.val
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec ord hd hhd_lt)
      intro u hu
      subst hu
      set u := ord.val[hd.val]
      have hu_live := hcur.inner.ord_live u (List.getElem_mem hhd_lt)
      have hhd1 : hd + 1#usize ⦃ hd1 => hd1.val = hd.val + 1 ⦄ := by
        have hmax : live.val.length ≤ Usize.max := live.property
        step; omega
      apply WP.spec_bind hhd1
      intro hd1 hhd1_eq
      have hu_off : u.val < offsets.length := by
        change u.val < offsets.val.length
        omega
      apply WP.spec_bind (Slice.index_usize_spec offsets u hu_off)
      intro start_e _
      have hu1 : u + 1#usize ⦃ i1 => i1.val = u.val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i1 hi1_eq
      have hi1_off : i1.val < offsets.length := by
        change i1.val < offsets.val.length
        omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i1 hi1_off)
      intro end_e _
      apply WP.spec_bind (bfs_csr_loop0_loop0_spec edges live n hn vis ord end_e start_e hcur.inner)
      rintro ⟨vis1, ord1⟩ ⟨hinv1, _, hord1_eq⟩
      change ok (cont (vis1, ord1, hd1)) ⦃ _ ⦄
      rw [WP.spec_ok]
      have hord_le_ord1 : ord.val.length ≤ ord1.val.length := by
        have := congrArg List.length hord1_eq
        simp only [List.length_map, List.length_append] at this
        omega
      refine ⟨⟨hinv1, by omega⟩, ?_⟩
      dsimp only [measure]
      omega
    · simp only [hlt, ↓reduceIte, WP.spec_ok]
      have hord_le : ord.val.length ≤ live.val.length := by
        rw [hcur.inner.ord_count, ← hcur.inner.vis_len]
        exact countTrue_le_length vis.val
      exact ⟨hord_le, hcur.inner.ord_live, hcur.inner.ord_nodup⟩
  · exact hinv

private theorem bfs_csr_loop0_refines
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (visited : alloc.vec.Vec Bool) (order : alloc.vec.Vec Std.Usize) (head : Std.Usize)
    (hinv : OuterInv live visited order head) :
    bfs_csr_loop0 offsets edges live n visited order head ⦃ res =>
      res.val.map (·.val) =
        bfsLoop (slicesToCsr offsets edges live).toGraph (live.val.length - head.val)
          (visitedFn visited)
          ((order.val.drop head.val).map (·.val))
          ((order.val.take head.val).map (·.val)) ⦄ := by
  let c := slicesToCsr offsets edges live
  let g := c.toGraph
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (vis, ord, hd) =>
      OuterInv live vis ord hd ∧
      bfsLoop g (live.val.length - hd.val) (visitedFn vis)
        ((ord.val.drop hd.val).map (·.val)) ((ord.val.take hd.val).map (·.val)) =
      bfsLoop g (live.val.length - head.val) (visitedFn visited)
        ((order.val.drop head.val).map (·.val)) ((order.val.take head.val).map (·.val))
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, hd) => live.val.length - hd.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      res.val.map (·.val) =
        bfsLoop g (live.val.length - head.val) (visitedFn visited)
          ((order.val.drop head.val).map (·.val)) ((order.val.take head.val).map (·.val)))
    (fun (vis, ord, hd) => bfs_csr_loop0.body offsets edges live n vis ord hd)
    (visited, order, head)
  apply hloop
  · rintro ⟨vis, ord, hd⟩ ⟨hcur, href⟩
    unfold bfs_csr_loop0.body
    by_cases hlt : hd < alloc.vec.Vec.len ord
    · simp only [hlt, ↓reduceIte]
      have hhd_lt : hd.val < ord.val.length := hlt
      have hord_le : ord.val.length ≤ live.val.length := by
        rw [hcur.inner.ord_count, ← hcur.inner.vis_len]
        exact countTrue_le_length vis.val
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec ord hd hhd_lt)
      intro u hu
      subst hu
      set u := ord.val[hd.val]
      have hu_live := hcur.inner.ord_live u (List.getElem_mem hhd_lt)
      have hhd1 : hd + 1#usize ⦃ hd1 => hd1.val = hd.val + 1 ⦄ := by
        have hmax : live.val.length ≤ Usize.max := live.property
        step; omega
      apply WP.spec_bind hhd1
      intro hd1 hhd1_eq
      have hu_off : u.val < offsets.length := by
        change u.val < offsets.val.length
        omega
      apply WP.spec_bind (Slice.index_usize_spec offsets u hu_off)
      intro start_e hstart_e
      have hu1 : u + 1#usize ⦃ i1 => i1.val = u.val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i1 hi1_eq
      have hi1_off : i1.val < offsets.length := by
        change i1.val < offsets.val.length
        omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i1 hi1_off)
      intro end_e hend_e
      apply WP.spec_bind (bfs_csr_loop0_loop0_spec edges live n hn vis ord end_e start_e hcur.inner)
      rintro ⟨vis1, ord1⟩ ⟨hinv1, hvis1_eq, hord1_eq⟩
      change ok (cont (vis1, ord1, hd1)) ⦃ _ ⦄
      rw [WP.spec_ok]
      have hord_le_ord1 : ord.val.length ≤ ord1.val.length := by
        have := congrArg List.length hord1_eq
        simp only [List.length_map, List.length_append] at this
        omega
      have hu1_off : u.val + 1 < offsets.val.length := by omega
      have hend_le_edges : end_e.val ≤ edges.val.length := by
        have h3 := hc.2.2.1 (u.val + 1) (by simpa [c, slicesToCsr] using hu1_off)
        have hpos : u.val + 1 < (slicesToCsr offsets edges live).offsets.size := by
          simpa [slicesToCsr] using hu1_off
        have h3' : (slicesToCsr offsets edges live).offsets[u.val + 1] ≤
            (slicesToCsr offsets edges live).edges.size := by
          have h3'' := h3
          rw [getElem!_pos (slicesToCsr offsets edges live).offsets (u.val + 1) hpos] at h3''
          exact h3''
        have hend_eq : end_e.val = offsets.val[u.val + 1].val := by
          rw [hend_e]; simp [hi1_eq]
        rw [hend_eq]
        simpa [slicesToCsr] using h3'
      have hnbrs : sliceList (edgesOnlyCsr edges live).edges
          start_e.val (min end_e.val edges.val.length) = g.neighbors u.val := by
        have hstart_eq : start_e.val = offsets.val[u.val].val := congrArg UScalar.val hstart_e
        have hend_eq : end_e.val = offsets.val[u.val + 1].val := by
          rw [hend_e]; simp [hi1_eq]
        rw [hstart_eq, hend_eq]
        have hsub := sliceList_to_graph_neighbors (live := live) hu1_off (by simpa [hend_eq] using hend_le_edges)
        simpa [g, c, edgesOnlyCsr, slicesToCsr] using hsub
      have hdrop_hd : (ord.val.drop hd.val).map (·.val) =
          u.val :: (ord.val.drop (hd.val + 1)).map (·.val) := by
        rw [List.drop_eq_getElem_cons hhd_lt, List.map_cons]
      have htake_hd1 : (ord1.val.take hd1.val).map (·.val) =
          (ord.val.take hd.val).map (·.val) ++ [u.val] := by
        rw [hhd1_eq, List.map_take, hord1_eq, List.take_append_of_le_length (by simp; omega),
          ← List.map_take, List.take_succ_eq_append_getElem hhd_lt, List.map_append, List.map_singleton]
      have hlive_eq : (edgesOnlyCsr edges live).toGraph.live = g.live := by
        funext y; simp [g, c, CsrGraph.toGraph, CsrGraph.liveFn, edgesOnlyCsr, slicesToCsr]
      have hcongr : ∀ (l : List Nat) (vis_fn : Nat → Bool) (acc : List Nat),
          enqueueNeighbors (edgesOnlyCsr edges live).toGraph l vis_fn acc =
          enqueueNeighbors g l vis_fn acc := by
        intro l
        induction l with
        | nil => intro vis_fn acc; rfl
        | cons a rest ih =>
            intro vis_fn acc
            simp only [enqueueNeighbors, hlive_eq]
            split
            · exact ih _ _
            · exact ih _ _
      have hdrop_hd1 : (ord1.val.drop hd1.val).map (·.val) =
          (ord.val.drop (hd.val + 1)).map (·.val) ++
            (enqueueNeighbors g (g.neighbors u.val) (visitedFn vis) []).2 := by
        rw [hhd1_eq, List.map_drop, hord1_eq, List.drop_append_of_le_length (by simp; omega),
          ← List.map_drop, hnbrs, hcongr]
      have hvis1_fun : visitedFn vis1 =
          (enqueueNeighbors g (g.neighbors u.val) (visitedFn vis) []).1 := by
        funext x
        rw [hvis1_eq x, hcongr, hnbrs]
      have hstep_fuel : live.val.length - hd.val = (live.val.length - hd1.val) + 1 := by
        omega
      refine ⟨⟨⟨hinv1, by omega⟩, ?_⟩, ?_⟩
      · rw [← href, hstep_fuel, hdrop_hd]
        simp only [bfsLoop]
        rw [← hdrop_hd1, ← htake_hd1, ← hvis1_fun]
      · dsimp only [measure]; omega
    · simp only [hlt, ↓reduceIte, WP.spec_ok]
      have hhd_eq : hd.val = ord.val.length := by
        have : ¬ hd.val < ord.val.length := hlt
        have := hcur.head_le
        omega
      have hdrop_nil : (ord.val.drop hd.val).map (·.val) = [] := by
        simp [hhd_eq]
      have htake_all : (ord.val.take hd.val).map (·.val) = ord.val.map (·.val) := by
        simp [hhd_eq]
      rw [← href, hdrop_nil, htake_all]
      cases hrem : live.val.length - hd.val <;> simp [bfsLoop]
  · exact ⟨hinv, rfl⟩

/-! ### Top-Level Theorems for Extracted `bfs_csr` -/

/--
Total correctness (termination, panic-freedom, bounds, live-node invariant, and
uniqueness) of the extracted Rust `bfs_csr` implementation on arbitrary slice inputs.
-/
theorem bfs_csr_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize) :
    bfs_csr offsets edges live start ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ := by
  unfold bfs_csr
  set n := Slice.len live
  have hn : n.val = live.val.length := by simp [n, Slice.len]
  by_cases hstart_oob : start ≥ n
  · simp only [hstart_oob, ↓reduceIte, WP.spec_ok]
    simp
  · simp only [hstart_oob, ↓reduceIte]
    have hstart_lt : start.val < live.val.length := by
      have : ¬ start.val ≥ n.val := hstart_oob
      omega
    apply WP.spec_bind (Slice.index_usize_spec live start hstart_lt)
    intro b hb
    subst hb
    by_cases hstart_live : live.val[start.val] = true
    · simp only [hstart_live, ↓reduceIte]
      by_cases hoff_short : Slice.len offsets ≤ n
      · simp only [hoff_short, ↓reduceIte, WP.spec_ok]
        simp
      · simp only [hoff_short, ↓reduceIte]
        have hoff_lt : n.val < offsets.val.length := by
          have : ¬ (Slice.len offsets).val ≤ n.val := hoff_short
          have hlen_off : (Slice.len offsets).val = offsets.val.length := by simp [Slice.len]
          omega
        have hclone : core.clone.CloneBool.clone false = ok false := rfl
        apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false n hclone)
        intro visited ⟨hvis_val, hvis_len⟩
        simp only [alloc.vec.Vec.index_mut_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec visited start (by omega))
        rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
        have hpush_len : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
          have hlive_max : live.val.length ≤ Usize.max := live.property
          simp; omega
        apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) start hpush_len)
        intro order horder_val
        have hvis_start : start.val < visited.val.length := by
          change start.val < visited.length at *
          omega
        have hinv_init : OuterInv live (visited.set start true) order 0#usize := by
          refine ⟨⟨?_, ?_, ?_, ?_, ?_⟩, ?_⟩
          · simp [hvis_len, hn]
          · simp [horder_val, hvis_val, hn,
              countTrue_set_true_of_false (List.replicate live.val.length false) start.val
                (by simp; exact hstart_lt) (by simp),
              countTrue_replicate_false]
          · intro x hx
            rw [horder_val] at hx
            have hnew_val : (alloc.vec.Vec.new Std.Usize).val = [] := rfl
            rw [hnew_val, List.nil_append] at hx
            simp only [List.mem_singleton] at hx
            subst hx
            exact ⟨hstart_lt, by simp [hstart_lt, hstart_live]⟩
          · simp [horder_val]
          · intro x
            rw [visitedFn_set_eq hvis_start, horder_val]
            have hnew_val : (alloc.vec.Vec.new Std.Usize).val = [] := rfl
            rw [hnew_val, List.nil_append]
            simp only [List.mem_singleton]
            constructor
            · intro hx
              split at hx
              · rename_i heq; subst heq; exact ⟨start, rfl, rfl⟩
              · simp [visitedFn, hvis_val] at hx
            · rintro ⟨y, rfl, rfl⟩
              simp
          · simp [horder_val]
        exact bfs_csr_loop0_total offsets edges live n hn hoff_lt
          (visited.set start true) order 0#usize hinv_init
    · have hstart_f : live.val[start.val] = false := by
        cases h : live.val[start.val] <;> simp_all
      simp only [hstart_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
      simp

/--
Refinement theorem: on any well-formed CSR graph, the extracted Rust `bfs_csr`
function terminates without panicking and produces the exact same visitation order
as the proved Lean specification `GraphinaVerification.bfsCsr`.
-/
theorem bfs_csr_refines_spec
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed) :
    bfs_csr offsets edges live start ⦃ res =>
      res.val.map (·.val) = bfsCsr (slicesToCsr offsets edges live) start.val ⦄ := by
  unfold bfs_csr
  set n := Slice.len live
  have hn : n.val = live.val.length := by simp [n, Slice.len]
  by_cases hstart_oob : start ≥ n
  · simp only [hstart_oob, ↓reduceIte, WP.spec_ok]
    have hge : live.val.length ≤ start.val := hstart_oob
    have hgl : (slicesToCsr offsets edges live).toGraph.live start.val = false := by
      simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr]
      intro hlt; omega
    simp [bfsCsr, bfs, hgl]
  · simp only [hstart_oob, ↓reduceIte]
    have hstart_lt : start.val < live.val.length := by
      have : ¬ start.val ≥ n.val := hstart_oob
      omega
    apply WP.spec_bind (Slice.index_usize_spec live start hstart_lt)
    intro b hb
    subst hb
    by_cases hstart_live : live.val[start.val] = true
    · simp only [hstart_live, ↓reduceIte]
      have hsz : offsets.val.length = live.val.length + 1 := by
        have h1 := hc.1
        simp only [slicesToCsr] at h1
        simpa using h1
      have hoff_not_short : ¬ Slice.len offsets ≤ n := by
        intro hle
        have hle' : offsets.val.length ≤ live.val.length := by simpa [n, Slice.len] using hle
        omega
      simp only [hoff_not_short, ↓reduceIte]
      have hoff_lt : n.val < offsets.val.length := by omega
      have hclone : core.clone.CloneBool.clone false = ok false := rfl
      apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false n hclone)
      intro visited ⟨hvis_val, hvis_len⟩
      simp only [alloc.vec.Vec.index_mut_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec visited start (by omega))
      rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
      have hpush_len : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
        have hlive_max : live.val.length ≤ Usize.max := live.property
        simp; omega
      apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) start hpush_len)
      intro order horder_val
      have hvis_start : start.val < visited.val.length := by
        change start.val < visited.length at *
        omega
      have hinv_init : OuterInv live (visited.set start true) order 0#usize := by
        refine ⟨⟨?_, ?_, ?_, ?_, ?_⟩, ?_⟩
        · simp [hvis_len, hn]
        · simp [horder_val, hvis_val, hn,
            countTrue_set_true_of_false (List.replicate live.val.length false) start.val
              (by simp; exact hstart_lt) (by simp),
            countTrue_replicate_false]
        · intro x hx
          rw [horder_val] at hx
          have hnew_val : (alloc.vec.Vec.new Std.Usize).val = [] := rfl
          rw [hnew_val, List.nil_append] at hx
          simp only [List.mem_singleton] at hx
          subst hx
          exact ⟨hstart_lt, by simp [hstart_lt, hstart_live]⟩
        · simp [horder_val]
        · intro x
          rw [visitedFn_set_eq hvis_start, horder_val]
          have hnew_val : (alloc.vec.Vec.new Std.Usize).val = [] := rfl
          rw [hnew_val, List.nil_append]
          simp only [List.mem_singleton]
          constructor
          · intro hx
            split at hx
            · rename_i heq; subst heq; exact ⟨start, rfl, rfl⟩
            · simp [visitedFn, hvis_val] at hx
          · rintro ⟨y, rfl, rfl⟩
            simp
        · simp [horder_val]
      have href := bfs_csr_loop0_refines offsets edges live n hn hoff_lt hc
        (visited.set start true) order 0#usize hinv_init
      apply WP.spec_mono href
      intro res hres
      rw [hres]
      have hgl : (slicesToCsr offsets edges live).toGraph.live start.val = true := by
        simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hstart_lt, hstart_live]
      have hvis_fn : visitedFn (visited.set start true) = fun x => x == start.val := by
        funext x
        rw [visitedFn_set_eq hvis_start]
        by_cases hx : x = start.val
        · subst hx; simp
        · simp [hx, visitedFn, hvis_val]
      have hdrop : (order.val.drop (0#usize).val).map (·.val) = [start.val] := by
        simp [horder_val, alloc.vec.Vec.new]
      have htake : (order.val.take (0#usize).val).map (·.val) = [] := by
        simp
      have hnb : (slicesToCsr offsets edges live).toGraph.nodeBound = live.val.length := by
        simp [CsrGraph.toGraph, slicesToCsr]
      simp only [bfsCsr, bfs, hgl, ↓reduceIte]
      rw [hvis_fn, hdrop, htake, hnb]
      simp
    · have hstart_f : live.val[start.val] = false := by
        cases h : live.val[start.val] <;> simp_all
      simp only [hstart_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
      have hgl : (slicesToCsr offsets edges live).toGraph.live start.val = false := by
        simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hstart_lt, hstart_f]
      simp [bfsCsr, bfs, hgl]

/-! ### End-to-End Correctness Corollaries on Extracted Rust `bfs_csr` -/

theorem bfs_csr_missing_start
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hmissing : (slicesToCsr offsets edges live).toGraph.live start.val = false) :
    bfs_csr offsets edges live start ⦃ res => res.val = [] ⦄ := by
  apply WP.spec_mono (bfs_csr_refines_spec offsets edges live start hc)
  intro res hres
  have hspec := bfs_missing_start hmissing
  change bfsCsr (slicesToCsr offsets edges live) start.val = [] at hspec
  rw [hspec] at hres
  exact List.map_eq_nil_iff.mp hres

theorem bfs_csr_head
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    bfs_csr offsets edges live start ⦃ res => (res.val.map (·.val)).head? = some start.val ⦄ := by
  apply WP.spec_mono (bfs_csr_refines_spec offsets edges live start hc)
  intro res hres
  rw [hres]
  exact bfs_head (CsrGraph.toGraph_wellFormed hc) hstart

theorem bfs_csr_mem_iff_reachable
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    bfs_csr offsets edges live start ⦃ res =>
      ∀ v, v ∈ res.val.map (·.val) ↔ (slicesToCsr offsets edges live).toGraph.Reachable start.val v ⦄ := by
  apply WP.spec_mono (bfs_csr_refines_spec offsets edges live start hc)
  intro res hres
  rw [hres]
  exact bfsCsr_mem_iff_reachable hc hstart

theorem bfs_csr_distance_monotone
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    bfs_csr offsets edges live start ⦃ res =>
      ∀ i j (hi : i < res.val.length) (hj : j < res.val.length), i ≤ j →
        ∀ di dj,
          (slicesToCsr offsets edges live).toGraph.MinDist start.val res.val[i].val di →
          (slicesToCsr offsets edges live).toGraph.MinDist start.val res.val[j].val dj →
          di ≤ dj ⦄ := by
  apply WP.spec_mono (bfs_csr_refines_spec offsets edges live start hc)
  rintro res hres i j hi hj hij di dj hdi hdj
  have hmono := bfs_distance_monotone (CsrGraph.toGraph_wellFormed hc) hstart
  have hi' : i < (bfs (slicesToCsr offsets edges live).toGraph start.val).length := by
    change i < (bfsCsr (slicesToCsr offsets edges live) start.val).length
    rw [← hres]; simpa using hi
  have hj' : j < (bfs (slicesToCsr offsets edges live).toGraph start.val).length := by
    change j < (bfsCsr (slicesToCsr offsets edges live) start.val).length
    rw [← hres]; simpa using hj
  have hdi' : (slicesToCsr offsets edges live).toGraph.MinDist start.val
      ((bfs (slicesToCsr offsets edges live).toGraph start.val)[i]'hi') di := by
    have hidx : (bfs (slicesToCsr offsets edges live).toGraph start.val)[i]'hi' = res.val[i].val := by
      have heq := congrArg (fun l => l[i]?) hres
      simp [hi, hi', bfsCsr] at heq
      exact heq.symm
    simpa [hidx] using hdi
  have hdj' : (slicesToCsr offsets edges live).toGraph.MinDist start.val
      ((bfs (slicesToCsr offsets edges live).toGraph start.val)[j]'hj') dj := by
    have hidx : (bfs (slicesToCsr offsets edges live).toGraph start.val)[j]'hj' = res.val[j].val := by
      have heq := congrArg (fun l => l[j]?) hres
      simp [hj, hj', bfsCsr] at heq
      exact heq.symm
    simpa [hidx] using hdj
  exact hmono i j hi' hj' hij di dj hdi' hdj'

end GraphinaVerification

end
