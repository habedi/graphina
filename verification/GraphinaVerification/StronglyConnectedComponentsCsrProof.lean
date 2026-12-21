module

public import Aeneas
public import StronglyConnectedComponentsCsr
public import GraphinaVerification.StronglyConnectedComponents
public import GraphinaVerification.BfsCsrProof
public import GraphinaVerification.DfsCsrProof

@[expose] public section

namespace GraphinaVerification

open Aeneas Aeneas.Std Result ControlFlow
open GraphinaStronglyConnectedComponentsCsr.community.connected_components

/-! ### Pass 1 Helpers and Invariants (`scc_finish_order_csr`) -/

private def sccStackRemEdges (edgeLen : Nat) (idxs : List Std.Usize) (sp : Nat) : Nat :=
  ((idxs.take sp).map (fun idx => edgeLen - idx.val)).sum

private theorem sccStackRemEdges_succ (edgeLen : Nat) (idxs : List Std.Usize) (k : Nat)
    (hk : k < idxs.length) :
    sccStackRemEdges edgeLen idxs (k + 1) =
      sccStackRemEdges edgeLen idxs k + (edgeLen - idxs[k].val) := by
  simp only [sccStackRemEdges, List.take_succ_eq_append_getElem hk, List.map_append,
    List.map_singleton, List.sum_append, List.sum_cons, List.sum_nil, Nat.add_zero]

private theorem sccStackRemEdges_set_lt (edgeLen : Nat) (idxs : List Std.Usize) (sp k : Nat)
    (v : Std.Usize) (hsp : sp ≤ idxs.length) (hk : k < sp)
    (hle : idxs[k].val + 1 ≤ edgeLen) (hv : v.val = idxs[k].val + 1) :
    sccStackRemEdges edgeLen (idxs.set k v) sp + 1 = sccStackRemEdges edgeLen idxs sp := by
  have hgen : ∀ (m : Nat), m ≤ sp →
      if k < m then
        sccStackRemEdges edgeLen (idxs.set k v) m + 1 = sccStackRemEdges edgeLen idxs m
      else
        sccStackRemEdges edgeLen (idxs.set k v) m = sccStackRemEdges edgeLen idxs m := by
    intro m hm
    induction m with
    | zero => simp [sccStackRemEdges]
    | succ m ih =>
        have ih' := ih (Nat.le_trans (Nat.le_succ m) hm)
        have hm_len : m < idxs.length := by omega
        have hm_set_len : m < (idxs.set k v).length := by simpa using hm_len
        rw [sccStackRemEdges_succ edgeLen (idxs.set k v) m hm_set_len,
          sccStackRemEdges_succ edgeLen idxs m hm_len]
        by_cases hkm : k < m
        · have hkm1 : k < m + 1 := by omega
          have hne : k ≠ m := by omega
          simp only [hkm, ↓reduceIte] at ih'
          simp only [hkm1, ↓reduceIte]
          rw [List.getElem_set_ne hne]
          omega
        · by_cases hkeq : k = m
          · subst hkeq
            have hkm1 : k < k + 1 := Nat.lt_succ_self k
            simp only [Nat.lt_irrefl, ↓reduceIte] at ih'
            simp only [hkm1, ↓reduceIte]
            rw [ih', List.getElem_set_self]
            omega
          · have hkm1 : ¬ k < m + 1 := by omega
            have hne : k ≠ m := hkeq
            simp only [hkm, ↓reduceIte] at ih'
            simp only [hkm1, ↓reduceIte]
            rw [ih', List.getElem_set_ne hne]
  have res := hgen sp (Nat.le_refl sp)
  simpa [hk] using res

private theorem sccStackRemEdges_set_top_and_push (edgeLen : Nat) (idxs : List Std.Usize)
    (sp : Nat) (v1 v2 : Std.Usize)
    (hsp_pos : 0 < sp) (hsp_lt : sp < idxs.length)
    (hle : idxs[sp - 1].val + 1 ≤ edgeLen) (hv1 : v1.val = idxs[sp - 1].val + 1) :
    sccStackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) (sp + 1) + 1 ≤
      sccStackRemEdges edgeLen idxs sp + edgeLen := by
  have h1 : sccStackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) (sp + 1) =
      sccStackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) sp +
        (edgeLen - (((idxs.set (sp - 1) v1).set sp v2)[sp]'(by simp; omega)).val) :=
    sccStackRemEdges_succ edgeLen _ sp (by simp; omega)
  have h2 : sccStackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) sp =
      sccStackRemEdges edgeLen (idxs.set (sp - 1) v1) sp := by
    rw [sccStackRemEdges, sccStackRemEdges, List.take_set_of_le (Nat.le_refl sp)]
  have h3 := sccStackRemEdges_set_lt edgeLen idxs sp (sp - 1) v1
    (Nat.le_of_lt hsp_lt) (by omega) hle hv1
  omega

private structure SccFinishInnerInv (live : Slice Bool)
    (vis : alloc.vec.Vec Bool) (fin stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (sp : Std.Usize) : Prop where
  vis_len : vis.val.length = live.val.length
  sn_len : stackNode.val.length = live.val.length
  si_len : stackIdx.val.length = live.val.length
  count_eq : fin.val.length + sp.val = countTrue vis.val
  fin_live : ∀ x ∈ fin.val, x.val < live.val.length ∧ live.val[x.val]! = true
  fin_nodup : fin.val.Nodup
  stack_nodup : (stackNode.val.take sp.val).Nodup
  disj : ∀ x ∈ fin.val, x ∉ stackNode.val.take sp.val
  vis_iff : ∀ x, visitedFn vis x = true ↔
    (∃ y ∈ fin.val, y.val = x) ∨ (∃ y ∈ stackNode.val.take sp.val, y.val = x)
  frames_live : ∀ k (hk : k < sp.val),
    let u := stackNode.val[k]'(by have := countTrue_le_length vis.val; omega)
    u.val < live.val.length ∧ live.val[u.val]! = true

private theorem scc_finish_inner_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (vis : alloc.vec.Vec Bool) (fin stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (sp : Std.Usize)
    (hinv : SccFinishInnerInv live vis fin stackNode stackIdx sp) :
    scc_finish_order_csr_loop0_loop0 offsets edges live n vis fin stackNode stackIdx sp ⦃ res =>
      SccFinishInnerInv live res.1 res.2.1 res.2.2.1 res.2.2.2 0#usize ∧
      countTrue vis.val ≤ countTrue res.1.val ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, f, sn, si, s) =>
      SccFinishInnerInv live v f sn si s ∧ countTrue vis.val ≤ countTrue v.val
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (v, _, _, si, s) =>
      (live.val.length - countTrue v.val) * (edges.val.length + 2) +
        sccStackRemEdges edges.val.length si.val s.val + s.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => SccFinishInnerInv live res.1 res.2.1 res.2.2.1 res.2.2.2 0#usize ∧
      countTrue vis.val ≤ countTrue res.1.val)
    (fun (v, f, sn, si, s) =>
      scc_finish_order_csr_loop0_loop0.body offsets edges live n v f sn si s)
    (vis, fin, stackNode, stackIdx, sp)
  apply hloop
  · rintro ⟨v, f, sn, si, s⟩ ⟨hcur, hct_mono⟩
    unfold scc_finish_order_csr_loop0_loop0.body
    have hct_le : countTrue v.val ≤ live.val.length := by
      have := countTrue_le_length v.val
      rw [hcur.vis_len] at this
      omega
    by_cases hs_pos : s > 0#usize
    · simp only [hs_pos, ↓reduceIte]
      have hs_val_pos : 0 < s.val := hs_pos
      have htop_spec : s - 1#usize ⦃ top => top.val = s.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind htop_spec
      intro top htop_eq
      have htop_sn : top.val < sn.length := by
        change top.val < sn.val.length
        have := hcur.count_eq
        rw [hcur.sn_len]
        omega
      have htop_si : top.val < si.length := by
        change top.val < si.val.length
        have := hcur.count_eq
        rw [hcur.si_len]
        omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec sn top htop_sn)
      intro u hu_eq
      subst hu_eq
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec si top htop_si)
      intro idx hidx_eq
      subst hidx_eq
      have hu_live := hcur.frames_live top.val (by omega)
      dsimp only at hu_live
      have hi_spec : sn.val[top.val] + 1#usize ⦃ i => i.val = (sn.val[top.val]).val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hi_spec
      intro i hi_eq
      have hi_off : i.val < offsets.length := by change i.val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i hi_off)
      intro end_e _
      have hf_lt_max : f.val.length < Usize.max := by
        have hmax : live.val.length ≤ Usize.max := live.property
        have hct_eq := hcur.count_eq
        have hct_le2 := countTrue_le_length v.val
        rw [hcur.vis_len] at hct_le2
        omega
      have hpop_post : ∀ (f1 : alloc.vec.Vec Std.Usize),
          f1.val = f.val ++ [sn.val[top.val]] →
          inv (v, f1, sn, si, top) ∧ measure (v, f1, sn, si, top) < measure (v, f, sn, si, s) := by
        intro f1 hf1_eq
        have htake_succ : sn.val.take s.val = sn.val.take top.val ++ [sn.val[top.val]] := by
          have h1 : s.val = top.val + 1 := by omega
          rw [h1, List.take_succ_eq_append_getElem (by omega)]
        have hu_not_f : sn.val[top.val] ∉ f.val := by
          intro hm
          apply hcur.disj (sn.val[top.val]) hm
          rw [htake_succ]
          exact List.mem_append.mpr (Or.inr List.mem_cons_self)
        have hnd_take : (sn.val.take s.val).Nodup := hcur.stack_nodup
        rw [htake_succ] at hnd_take
        have htake_nd_parts := List.nodup_append.mp hnd_take
        have hu_not_take_top : sn.val[top.val] ∉ sn.val.take top.val := by
          intro hm
          exact htake_nd_parts.2.2 _ hm _ List.mem_cons_self rfl
        have hinv_pop : SccFinishInnerInv live v f1 sn si top := by
          refine ⟨hcur.vis_len, hcur.sn_len, hcur.si_len, ?_, ?_, ?_, htake_nd_parts.1, ?_, ?_, ?_⟩
          · rw [hf1_eq, List.length_append, List.length_singleton]
            have := hcur.count_eq; omega
          · intro x hx
            rw [hf1_eq] at hx
            rcases List.mem_append.mp hx with h1 | h2
            · exact hcur.fin_live x h1
            · simp only [List.mem_singleton] at h2; subst h2; exact hu_live
          · rw [hf1_eq]
            exact List.nodup_append.mpr ⟨hcur.fin_nodup, List.nodup_singleton _,
              fun a ha b hb hab => by simp at hb; subst hb hab; exact hu_not_f ha⟩
          · intro x hx hm
            rw [hf1_eq] at hx
            rcases List.mem_append.mp hx with h1 | h2
            · apply hcur.disj x h1
              rw [htake_succ]
              exact List.mem_append.mpr (Or.inl hm)
            · simp only [List.mem_singleton] at h2; subst h2
              exact hu_not_take_top hm
          · intro x
            rw [hcur.vis_iff x, hf1_eq]
            constructor
            · rintro (⟨y, hy, rfl⟩ | ⟨y, hy, rfl⟩)
              · exact Or.inl ⟨y, List.mem_append.mpr (Or.inl hy), rfl⟩
              · rw [htake_succ] at hy
                rcases List.mem_append.mp hy with h1 | h2
                · exact Or.inr ⟨y, h1, rfl⟩
                · simp only [List.mem_singleton] at h2
                  exact Or.inl ⟨sn.val[top.val], List.mem_append.mpr (Or.inr List.mem_cons_self),
                    congrArg (fun z : Std.Usize => z.val) h2.symm⟩
            · rintro (⟨y, hy, rfl⟩ | ⟨y, hy, rfl⟩)
              · rcases List.mem_append.mp hy with h1 | h2
                · exact Or.inl ⟨y, h1, rfl⟩
                · simp only [List.mem_singleton] at h2
                  exact Or.inr ⟨sn.val[top.val],
                    by rw [htake_succ]; exact List.mem_append.mpr (Or.inr List.mem_cons_self),
                    congrArg (fun z : Std.Usize => z.val) h2.symm⟩
              · exact Or.inr ⟨y, by rw [htake_succ]; exact List.mem_append.mpr (Or.inl hy), rfl⟩
          · intro k hk
            exact hcur.frames_live k (by omega)
        have hrem_le : sccStackRemEdges edges.val.length si.val top.val ≤
            sccStackRemEdges edges.val.length si.val s.val := by
          have hs_eq : s.val = top.val + 1 := by omega
          rw [hs_eq, sccStackRemEdges_succ edges.val.length si.val top.val (by omega)]
          omega
        refine ⟨⟨hinv_pop, hct_mono⟩, ?_⟩
        dsimp only [measure]
        omega
      by_cases hidx_end : si.val[top.val] < end_e
      · simp only [hidx_end, ↓reduceIte]
        have hlen_edges : (Slice.len edges).val = edges.val.length := rfl
        by_cases hidx_edges : si.val[top.val] < Slice.len edges
        · simp only [hidx_edges, ↓reduceIte]
          have hidx_lt_edges : (si.val[top.val]).val < edges.length := by
            change (si.val[top.val]).val < edges.val.length
            have : (si.val[top.val]).val < (Slice.len edges).val := hidx_edges
            omega
          have hi2_spec : si.val[top.val] + 1#usize ⦃ i2 => i2.val = (si.val[top.val]).val + 1 ⦄ := by
            have hmax : edges.val.length ≤ Usize.max := edges.property
            step; omega
          apply WP.spec_bind hi2_spec
          intro i2 hi2_eq
          simp only [alloc.vec.Vec.index_mut_slice_index]
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si top htop_si)
          rintro ⟨_, index_mut_back⟩ ⟨_, hsi_back⟩
          apply WP.spec_bind (Slice.index_usize_spec edges (si.val[top.val]) hidx_lt_edges)
          intro v_nbr _
          let si1 := index_mut_back i2
          have hsi1_eq : si1 = si.set top i2 := congrFun hsi_back i2
          have hcount := hcur.count_eq
          have hle_ct := countTrue_le_length v.val
          rw [hcur.vis_len] at hle_ct
          have hsi_len := hcur.si_len
          have h_lt : (si.val[top.val]).val < edges.val.length := hidx_lt_edges
          have hrem_inc := sccStackRemEdges_set_lt edges.val.length si.val s.val top.val i2
            (by omega) (by omega) (by omega) hi2_eq
          have hinv_inc : SccFinishInnerInv live v f sn si1 s := by
            refine ⟨hcur.vis_len, hcur.sn_len, ?_, hcur.count_eq, hcur.fin_live,
              hcur.fin_nodup, hcur.stack_nodup, hcur.disj, hcur.vis_iff, hcur.frames_live⟩
            rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.si_len]
          have hskip_post : inv (v, f, sn, si1, s) ∧ measure (v, f, sn, si1, s) < measure (v, f, sn, si, s) := by
            refine ⟨⟨hinv_inc, hct_mono⟩, ?_⟩
            dsimp only [measure]
            rw [hsi1_eq, alloc.vec.Vec.set_val_eq]
            omega
          by_cases hv_lt : v_nbr < n
          · simp only [hv_lt, ↓reduceIte]
            have hv_live_len : v_nbr.val < live.length := by
              change v_nbr.val < live.val.length
              have : v_nbr.val < n.val := hv_lt
              omega
            apply WP.spec_bind (Slice.index_usize_spec live v_nbr hv_live_len)
            intro b_live hb_live
            by_cases hb_true : b_live = true
            · simp only [hb_true, ↓reduceIte]
              have hvis_len := hcur.vis_len
              have hv_vis_len : v_nbr.val < v.length := by
                change v_nbr.val < v.val.length
                have : v_nbr.val < n.val := hv_lt
                omega
              apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v v_nbr hv_vis_len)
              intro b_vis hb_vis
              by_cases hb_vis_true : b_vis = true
              · simp only [hb_vis_true, ↓reduceIte]
                change ok (cont (v, f, sn, si1, s)) ⦃ _ ⦄
                rw [WP.spec_ok]
                exact hskip_post
              · simp only [hb_vis_true, Bool.false_eq_true, ↓reduceIte]
                have hb_vis_false : v.val[v_nbr.val] = false := by
                  have h1 : b_vis = false := Bool.eq_false_iff.mpr hb_vis_true
                  simpa [h1] using hb_vis.symm
                have hv_not_vis : visitedFn v v_nbr.val = false := by
                  dsimp [visitedFn]; split_ifs with h; exact hb_vis_false; exact absurd hv_vis_len h
                have hv_not_f : ∀ y ∈ f.val, y.val ≠ v_nbr.val := by
                  intro y hy heq
                  have ht := (hcur.vis_iff v_nbr.val).mpr (Or.inl ⟨y, hy, heq⟩)
                  rw [hv_not_vis] at ht
                  contradiction
                have hv_not_sn : ∀ y ∈ sn.val.take s.val, y.val ≠ v_nbr.val := by
                  intro y hy heq
                  have ht := (hcur.vis_iff v_nbr.val).mpr (Or.inr ⟨y, hy, heq⟩)
                  rw [hv_not_vis] at ht
                  contradiction
                have hct_lt : countTrue v.val < live.val.length := by
                  have h1 : countTrue (v.val.set v_nbr.val true) = countTrue v.val + 1 :=
                    countTrue_set_true_of_false v.val v_nbr.val (by omega) hb_vis_false
                  have h2 := countTrue_le_length (v.val.set v_nbr.val true)
                  rw [List.length_set, hcur.vis_len] at h2
                  omega
                have hs_lt_n : s.val < live.val.length := by omega
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v v_nbr hv_vis_len)
                rintro ⟨_, v_back⟩ ⟨_, hv_back⟩
                have hsn_len := hcur.sn_len
                have hs_sn : s.val < sn.length := by change s.val < sn.val.length; omega
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec sn s hs_sn)
                rintro ⟨_, sn_back⟩ ⟨_, hsn_back⟩
                have hv_off : v_nbr.val < offsets.length := by
                  change v_nbr.val < offsets.val.length
                  have : v_nbr.val < n.val := hv_lt
                  omega
                apply WP.spec_bind (Slice.index_usize_spec offsets v_nbr hv_off)
                intro i3 _
                have hs_si1 : s.val < si1.length := by
                  change s.val < si1.val.length
                  rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set]
                  omega
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si1 s hs_si1)
                rintro ⟨_, si_back⟩ ⟨_, hsi1_back⟩
                have hsp1_spec : s + 1#usize ⦃ sp1 => sp1.val = s.val + 1 ⦄ := by
                  have hmax : live.val.length ≤ Usize.max := live.property
                  step; omega
                apply WP.spec_bind hsp1_spec
                intro sp1 hsp1_eq
                let v1 := v_back true
                let sn1 := sn_back v_nbr
                let si2 := si_back i3
                have hv1_eq : v1 = v.set v_nbr true := congrFun hv_back true
                have hsn1_eq : sn1 = sn.set s v_nbr := congrFun hsn_back v_nbr
                have hsi2_eq : si2 = si1.set s i3 := congrFun hsi1_back i3
                change ok (cont (v1, f, sn1, si2, sp1)) ⦃ _ ⦄
                rw [WP.spec_ok]
                have hct1 : countTrue v1.val = countTrue v.val + 1 := by
                  rw [hv1_eq, alloc.vec.Vec.set_val_eq]
                  exact countTrue_set_true_of_false v.val v_nbr.val (by omega) hb_vis_false
                have htake_sn1 : sn1.val.take sp1.val = sn.val.take s.val ++ [v_nbr] := by
                  rw [hsn1_eq, alloc.vec.Vec.set_val_eq, hsp1_eq,
                    List.take_succ_eq_append_getElem (by simp; omega),
                    List.take_set_of_le (Nat.le_refl s.val), List.getElem_set_self]
                have hv_not_take_s : v_nbr ∉ sn.val.take s.val := by
                  intro hm
                  exact hv_not_sn v_nbr hm rfl
                have hinv_push : SccFinishInnerInv live v1 f sn1 si2 sp1 := by
                  refine ⟨?_, ?_, ?_, ?_, hcur.fin_live, hcur.fin_nodup, ?_, ?_, ?_, ?_⟩
                  · rw [hv1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.vis_len]
                  · rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.sn_len]
                  · rw [hsi2_eq, alloc.vec.Vec.set_val_eq, List.length_set, hsi1_eq,
                      alloc.vec.Vec.set_val_eq, List.length_set, hcur.si_len]
                  · rw [hct1, hsp1_eq]; have := hcur.count_eq; omega
                  · rw [htake_sn1]
                    exact List.nodup_append.mpr ⟨hcur.stack_nodup, List.nodup_singleton _,
                      fun a ha b hb hab => by simp at hb; subst hb hab; exact hv_not_take_s ha⟩
                  · intro x hx hm
                    rw [htake_sn1] at hm
                    rcases List.mem_append.mp hm with h1 | h2
                    · exact hcur.disj x hx h1
                    · simp only [List.mem_singleton] at h2; subst h2
                      exact hv_not_f x hx rfl
                  · intro x
                    rw [hv1_eq, visitedFn_set_eq (by omega), htake_sn1]
                    by_cases hxv : x = v_nbr.val
                    · subst hxv
                      simp only [↓reduceIte, true_iff]
                      exact Or.inr ⟨v_nbr, List.mem_append.mpr (Or.inr List.mem_cons_self), rfl⟩
                    · simp only [hxv, ↓reduceIte, hcur.vis_iff x]
                      constructor
                      · rintro (h | ⟨y, hy, rfl⟩)
                        · exact Or.inl h
                        · exact Or.inr ⟨y, List.mem_append.mpr (Or.inl hy), rfl⟩
                      · rintro (h | ⟨y, hy, rfl⟩)
                        · exact Or.inl h
                        · rcases List.mem_append.mp hy with h1 | h2
                          · exact Or.inr ⟨y, h1, rfl⟩
                          · simp only [List.mem_singleton] at h2; subst h2; exact absurd rfl hxv
                  · intro k hk
                    have hk_sn1 : k < sn1.val.length := by
                      rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set]; omega
                    change (sn1.val[k]'hk_sn1).val < live.val.length ∧
                      live.val[(sn1.val[k]'hk_sn1).val]! = true
                    by_cases hks : k = s.val
                    · subst hks
                      have hsn1_s : sn1.val[s.val]'hk_sn1 = v_nbr := by
                        simp [hsn1_eq, alloc.vec.Vec.set_val_eq]
                      have : v_nbr.val < n.val := hv_lt
                      rw [hsn1_s, getElem!_pos live.val v_nbr.val (by omega), ← hb_live, hb_true]
                      exact ⟨by omega, rfl⟩
                    · have hk_sn : k < sn.val.length := by omega
                      have hsn1_k : sn1.val[k]'hk_sn1 = sn.val[k]'hk_sn := by
                        simp [hsn1_eq, alloc.vec.Vec.set_val_eq, List.getElem_set_ne (Ne.symm hks)]
                      rw [hsn1_k]
                      exact hcur.frames_live k (by omega)
                refine ⟨⟨hinv_push, by omega⟩, ?_⟩
                dsimp only [measure]
                have htop_eq' : top.val = s.val - 1 := by omega
                have hpush_rem := sccStackRemEdges_set_top_and_push edges.val.length si.val s.val i2 i3
                  hs_val_pos (by omega) (by simp only [← htop_eq']; omega) (by simp only [← htop_eq']; exact hi2_eq)
                have htop_eq'' : s.val - 1 = top.val := by omega
                rw [htop_eq''] at hpush_rem
                have hsi2_val : si2.val = (si.val.set top.val i2).set s.val i3 := by
                  rw [hsi2_eq, alloc.vec.Vec.set_val_eq, hsi1_eq, alloc.vec.Vec.set_val_eq]
                rw [hct1, hsi2_val, hsp1_eq]
                have hrem_new_le : sccStackRemEdges edges.val.length ((si.val.set top.val i2).set s.val i3) (s.val + 1) ≤
                    sccStackRemEdges edges.val.length si.val s.val + edges.val.length := by omega
                have hmul : (live.val.length - (countTrue v.val + 1)) * (edges.val.length + 2) +
                    (edges.val.length + 2) =
                    (live.val.length - countTrue v.val) * (edges.val.length + 2) := by
                  have : live.val.length - countTrue v.val =
                      (live.val.length - (countTrue v.val + 1)) + 1 := by omega
                  rw [this, Nat.add_mul, Nat.one_mul]
                omega
            · simp only [hb_true, Bool.false_eq_true, ↓reduceIte]
              change ok (cont (v, f, sn, si1, s)) ⦃ _ ⦄
              rw [WP.spec_ok]
              exact hskip_post
          · simp only [hv_lt, ↓reduceIte]
            change ok (cont (v, f, sn, si1, s)) ⦃ _ ⦄
            rw [WP.spec_ok]
            exact hskip_post
        · simp only [hidx_edges, ↓reduceIte]
          apply WP.spec_bind (alloc.vec.Vec.push_spec f (sn.val[top.val]) hf_lt_max)
          intro f1 hf1
          change ok (cont (v, f1, sn, si, top)) ⦃ _ ⦄
          rw [WP.spec_ok]
          exact hpop_post f1 (by simpa using hf1)
      · simp only [hidx_end, ↓reduceIte]
        apply WP.spec_bind (alloc.vec.Vec.push_spec f (sn.val[top.val]) hf_lt_max)
        intro f1 hf1
        change ok (cont (v, f1, sn, si, top)) ⦃ _ ⦄
        rw [WP.spec_ok]
        exact hpop_post f1 (by simpa using hf1)
    · simp only [hs_pos, ↓reduceIte, WP.spec_ok]
      have hs0 : s = 0#usize := by scalar_tac
      subst hs0
      exact ⟨hcur, hct_mono⟩
  · exact ⟨hinv, Nat.le_refl _⟩

private def sccStackFrames (c : CsrGraph) (sn si : List Std.Usize) (sp : Nat) :
    List (Nat × List Nat) :=
  ((List.range sp).reverse).map (fun k =>
    let u := (sn[k]!).val
    let idx := (si[k]!).val
    (u, sliceList c.edges idx (c.offsets[u + 1]!)))

private theorem sccStackFrames_succ (c : CsrGraph) (sn si : List Std.Usize) (top : Nat) :
    sccStackFrames c sn si (top + 1) =
      ((sn[top]!).val, sliceList c.edges (si[top]!).val (c.offsets[(sn[top]!).val + 1]!)) ::
        sccStackFrames c sn si top := by
  simp only [sccStackFrames, List.range_succ, List.reverse_append, List.reverse_cons,
    List.reverse_nil, List.nil_append, List.singleton_append, List.map_cons]

private theorem sccStackFrames_congr (c : CsrGraph) (sn₁ sn₂ si₁ si₂ : List Std.Usize) (sp : Nat)
    (hsn : ∀ k, k < sp → sn₁[k]! = sn₂[k]!)
    (hsi : ∀ k, k < sp → si₁[k]! = si₂[k]!) :
    sccStackFrames c sn₁ si₁ sp = sccStackFrames c sn₂ si₂ sp := by
  simp only [sccStackFrames]
  apply List.map_congr_left
  intro k hk
  have hlt : k < sp := List.mem_range.mp (List.mem_reverse.mp hk)
  rw [hsn k hlt, hsi k hlt]

private theorem scc_finish_inner_refines
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (vis : alloc.vec.Vec Bool) (fin stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (sp : Std.Usize)
    (hinv : SccFinishInnerInv live vis fin stackNode stackIdx sp)
    (target : (Nat → Bool) × List Nat)
    (htarget : ∀ f,
      unvisitedCost (slicesToCsr offsets edges live).toGraph (visitedFn vis) +
        stackCost (sccStackFrames (slicesToCsr offsets edges live) stackNode.val stackIdx.val sp.val) ≤ f →
      postorderDfsLoop (slicesToCsr offsets edges live).toGraph f (visitedFn vis)
        (sccStackFrames (slicesToCsr offsets edges live) stackNode.val stackIdx.val sp.val)
        (fin.val.map (·.val)) = target) :
    scc_finish_order_csr_loop0_loop0 offsets edges live n vis fin stackNode stackIdx sp ⦃ res =>
      SccFinishInnerInv live res.1 res.2.1 res.2.2.1 res.2.2.2 0#usize ∧
      (∀ x, visitedFn res.1 x = target.1 x) ∧
      res.2.1.val.map (·.val) = target.2 ⦄ := by
  let c := slicesToCsr offsets edges live
  have hwf : c.toGraph.WellFormed := CsrGraph.toGraph_wellFormed hc
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, f, sn, si, s) =>
      SccFinishInnerInv live v f sn si s ∧
      (∀ g_f,
        unvisitedCost c.toGraph (visitedFn v) +
          stackCost (sccStackFrames c sn.val si.val s.val) ≤ g_f →
        postorderDfsLoop c.toGraph g_f (visitedFn v) (sccStackFrames c sn.val si.val s.val)
          (f.val.map (·.val)) = target)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (v, _, _, si, s) =>
      (live.val.length - countTrue v.val) * (edges.val.length + 2) +
        sccStackRemEdges edges.val.length si.val s.val + s.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => SccFinishInnerInv live res.1 res.2.1 res.2.2.1 res.2.2.2 0#usize ∧
      (∀ x, visitedFn res.1 x = target.1 x) ∧
      res.2.1.val.map (·.val) = target.2)
    (fun (v, f, sn, si, s) =>
      scc_finish_order_csr_loop0_loop0.body offsets edges live n v f sn si s)
    (vis, fin, stackNode, stackIdx, sp)
  apply hloop
  · rintro ⟨v, f, sn, si, s⟩ ⟨hcur, hcur_t⟩
    unfold scc_finish_order_csr_loop0_loop0.body
    have hct_le : countTrue v.val ≤ live.val.length := by
      have := countTrue_le_length v.val
      rw [hcur.vis_len] at this
      omega
    rcases hc with ⟨hoff_sz, hoff_mono, hoff_bnd, hedge_bnd, _⟩
    have hc_off_len : c.offsets.size = live.val.length + 1 := by simpa [c, slicesToCsr] using hoff_sz
    have hc_edges_len : c.edges.size = edges.val.length := by simp [c, slicesToCsr]
    by_cases hs_pos : s > 0#usize
    · simp only [hs_pos, ↓reduceIte]
      have hs_val_pos : 0 < s.val := hs_pos
      have htop_spec : s - 1#usize ⦃ top => top.val = s.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind htop_spec
      intro top htop_eq
      have htop_sn : top.val < sn.length := by
        change top.val < sn.val.length
        have := hcur.count_eq
        rw [hcur.sn_len]
        omega
      have htop_si : top.val < si.length := by
        change top.val < si.val.length
        have := hcur.count_eq
        rw [hcur.si_len]
        omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec sn top htop_sn)
      intro u hu_eq
      subst hu_eq
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec si top htop_si)
      intro idx hidx_eq
      subst hidx_eq
      have hu_live := hcur.frames_live top.val (by omega)
      dsimp only at hu_live
      have hi_spec : sn.val[top.val] + 1#usize ⦃ i => i.val = (sn.val[top.val]).val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hi_spec
      intro i hi_eq
      have hi_off : i.val < offsets.length := by change i.val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i hi_off)
      intro end_e hend_e
      have hend_e_val : end_e.val = c.offsets[(sn.val[top.val]).val + 1]! := by
        simp only [c, slicesToCsr]
        rw [getElem!_pos _ _ (by simp; omega)]
        simp only [List.getElem_toArray, List.getElem_map, ← hi_eq]
        exact congrArg (fun z : Std.Usize => z.val) hend_e
      have hend_le_edges : end_e.val ≤ edges.val.length := by
        have h1 := hoff_bnd i.val (by simpa [c, slicesToCsr] using hi_off)
        have h2 : end_e.val = (offsets.val[i.val]'(by omega)).val :=
          congrArg (fun z : Std.Usize => z.val) hend_e
        simp only [slicesToCsr, List.size_toArray, List.length_map] at h1
        rw [getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; omega)] at h1
        simp only [List.getElem_toArray, List.getElem_map] at h1
        omega
      have hf_lt_max : f.val.length < Usize.max := by
        have hmax : live.val.length ≤ Usize.max := live.property
        have hct_eq := hcur.count_eq
        have hct_le2 := countTrue_le_length v.val
        rw [hcur.vis_len] at hct_le2
        omega
      have hpop_post :
          end_e.val ≤ (si.val[top.val]).val →
          ∀ (f1 : alloc.vec.Vec Std.Usize),
          f1.val = f.val ++ [sn.val[top.val]] →
          inv (v, f1, sn, si, top) ∧ measure (v, f1, sn, si, top) < measure (v, f, sn, si, s) := by
        intro hdone f1 hf1_eq
        have htake_succ : sn.val.take s.val = sn.val.take top.val ++ [sn.val[top.val]] := by
          have h1 : s.val = top.val + 1 := by omega
          rw [h1, List.take_succ_eq_append_getElem (by omega)]
        have hu_not_f : sn.val[top.val] ∉ f.val := by
          intro hm
          apply hcur.disj (sn.val[top.val]) hm
          rw [htake_succ]
          exact List.mem_append.mpr (Or.inr List.mem_cons_self)
        have hnd_take : (sn.val.take s.val).Nodup := hcur.stack_nodup
        rw [htake_succ] at hnd_take
        have htake_nd_parts := List.nodup_append.mp hnd_take
        have hu_not_take_top : sn.val[top.val] ∉ sn.val.take top.val := by
          intro hm
          exact htake_nd_parts.2.2 _ hm _ List.mem_cons_self rfl
        have hinv_pop : SccFinishInnerInv live v f1 sn si top := by
          refine ⟨hcur.vis_len, hcur.sn_len, hcur.si_len, ?_, ?_, ?_, htake_nd_parts.1, ?_, ?_, ?_⟩
          · rw [hf1_eq, List.length_append, List.length_singleton]
            have := hcur.count_eq; omega
          · intro x hx
            rw [hf1_eq] at hx
            rcases List.mem_append.mp hx with h1 | h2
            · exact hcur.fin_live x h1
            · simp only [List.mem_singleton] at h2; subst h2; exact hu_live
          · rw [hf1_eq]
            exact List.nodup_append.mpr ⟨hcur.fin_nodup, List.nodup_singleton _,
              fun a ha b hb hab => by simp at hb; subst hb hab; exact hu_not_f ha⟩
          · intro x hx hm
            rw [hf1_eq] at hx
            rcases List.mem_append.mp hx with h1 | h2
            · apply hcur.disj x h1
              rw [htake_succ]
              exact List.mem_append.mpr (Or.inl hm)
            · simp only [List.mem_singleton] at h2; subst h2
              exact hu_not_take_top hm
          · intro x
            rw [hcur.vis_iff x, hf1_eq]
            constructor
            · rintro (⟨y, hy, rfl⟩ | ⟨y, hy, rfl⟩)
              · exact Or.inl ⟨y, List.mem_append.mpr (Or.inl hy), rfl⟩
              · rw [htake_succ] at hy
                rcases List.mem_append.mp hy with h1 | h2
                · exact Or.inr ⟨y, h1, rfl⟩
                · simp only [List.mem_singleton] at h2
                  exact Or.inl ⟨sn.val[top.val], List.mem_append.mpr (Or.inr List.mem_cons_self),
                    congrArg (fun z : Std.Usize => z.val) h2.symm⟩
            · rintro (⟨y, hy, rfl⟩ | ⟨y, hy, rfl⟩)
              · rcases List.mem_append.mp hy with h1 | h2
                · exact Or.inl ⟨y, h1, rfl⟩
                · simp only [List.mem_singleton] at h2
                  exact Or.inr ⟨sn.val[top.val],
                    by rw [htake_succ]; exact List.mem_append.mpr (Or.inr List.mem_cons_self),
                    congrArg (fun z : Std.Usize => z.val) h2.symm⟩
              · exact Or.inr ⟨y, by rw [htake_succ]; exact List.mem_append.mpr (Or.inl hy), rfl⟩
          · intro k hk
            exact hcur.frames_live k (by omega)
        have hrem_le : sccStackRemEdges edges.val.length si.val top.val ≤
            sccStackRemEdges edges.val.length si.val s.val := by
          have hs_eq : s.val = top.val + 1 := by omega
          rw [hs_eq, sccStackRemEdges_succ edges.val.length si.val top.val (by omega)]
          omega
        refine ⟨⟨hinv_pop, ?_⟩, ?_⟩
        · intro g_f hg_f
          have hs_eq : s.val = top.val + 1 := by omega
          have hslice_nil : sliceList c.edges (si.val[top.val]).val (c.offsets[(sn.val[top.val]).val + 1]!) = [] := by
            apply sliceList_empty_of_le
            rw [← hend_e_val]
            exact hdone
          have hsf_top : sccStackFrames c sn.val si.val s.val =
              ((sn.val[top.val]).val, []) :: sccStackFrames c sn.val si.val top.val := by
            rw [hs_eq, sccStackFrames_succ, getElem!_pos sn.val top.val (by omega),
              getElem!_pos si.val top.val (by omega), hslice_nil]
          have hf_step := hcur_t (g_f + 1) (by
            rw [hsf_top]
            simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hg_f ⊢
            omega)
          rw [hsf_top] at hf_step
          simp only [postorderDfsLoop, hf1_eq, List.map_append, List.map_cons, List.map_nil] at hf_step ⊢
          exact hf_step
        · dsimp only [measure]
          omega
      by_cases hidx_end : si.val[top.val] < end_e
      · simp only [hidx_end, ↓reduceIte]
        have hidx_edges : si.val[top.val] < Slice.len edges := by
          have hlen_edges : (Slice.len edges).val = edges.val.length := rfl
          change (si.val[top.val]).val < (Slice.len edges).val
          have : (si.val[top.val]).val < end_e.val := hidx_end
          omega
        simp only [hidx_edges, ↓reduceIte]
        have hidx_lt_edges : (si.val[top.val]).val < edges.length := by
          change (si.val[top.val]).val < edges.val.length
          have : (si.val[top.val]).val < end_e.val := hidx_end
          omega
        have hi2_spec : si.val[top.val] + 1#usize ⦃ i2 => i2.val = (si.val[top.val]).val + 1 ⦄ := by
          have hmax : edges.val.length ≤ Usize.max := edges.property
          step; omega
        apply WP.spec_bind hi2_spec
        intro i2 hi2_eq
        simp only [alloc.vec.Vec.index_mut_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si top htop_si)
        rintro ⟨_, index_mut_back⟩ ⟨_, hsi_back⟩
        apply WP.spec_bind (Slice.index_usize_spec edges (si.val[top.val]) hidx_lt_edges)
        intro v_nbr hv_nbr
        let si1 := index_mut_back i2
        have hsi1_eq : si1 = si.set top i2 := congrFun hsi_back i2
        have hcount := hcur.count_eq
        have hle_ct := countTrue_le_length v.val
        rw [hcur.vis_len] at hle_ct
        have hsi_len := hcur.si_len
        have h_lt : (si.val[top.val]).val < edges.val.length := hidx_lt_edges
        have hrem_inc := sccStackRemEdges_set_lt edges.val.length si.val s.val top.val i2
          (by omega) (by omega) (by omega) hi2_eq
        have hinv_inc : SccFinishInnerInv live v f sn si1 s := by
          refine ⟨hcur.vis_len, hcur.sn_len, ?_, hcur.count_eq, hcur.fin_live,
            hcur.fin_nodup, hcur.stack_nodup, hcur.disj, hcur.vis_iff, hcur.frames_live⟩
          rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.si_len]
        have hs_eq : s.val = top.val + 1 := by omega
        have hslice_cons :
            sliceList c.edges (si.val[top.val]).val (c.offsets[(sn.val[top.val]).val + 1]!) =
              v_nbr.val :: sliceList c.edges i2.val (c.offsets[(sn.val[top.val]).val + 1]!) := by
          have h1 := sliceList_succ_of_lt (xs := c.edges)
            (idx := (si.val[top.val]).val) (hi := c.offsets[(sn.val[top.val]).val + 1]!)
            (by rw [← hend_e_val]; exact hidx_end) (by simpa [c, slicesToCsr] using hidx_lt_edges)
          have hv_edges : c.edges[(si.val[top.val]).val]'(by simpa [c, slicesToCsr] using hidx_lt_edges) = v_nbr.val := by
            simp only [c, slicesToCsr, List.getElem_toArray, List.getElem_map]
            exact congrArg (fun z : Std.Usize => z.val) hv_nbr.symm
          rw [h1, hv_edges, hi2_eq]
        have hsf_before : sccStackFrames c sn.val si.val s.val =
            ((sn.val[top.val]).val,
              v_nbr.val :: sliceList c.edges i2.val (c.offsets[(sn.val[top.val]).val + 1]!)) ::
              sccStackFrames c sn.val si.val top.val := by
          rw [hs_eq, sccStackFrames_succ, getElem!_pos sn.val top.val (by omega),
            getElem!_pos si.val top.val (by omega), hslice_cons]
        have hsf_after : sccStackFrames c sn.val si1.val s.val =
            ((sn.val[top.val]).val,
              sliceList c.edges i2.val (c.offsets[(sn.val[top.val]).val + 1]!)) ::
              sccStackFrames c sn.val si.val top.val := by
          rw [hs_eq, sccStackFrames_succ, hsi1_eq, alloc.vec.Vec.set_val_eq,
            getElem!_pos sn.val top.val (by omega),
            getElem!_pos (si.val.set top.val i2) top.val (by simp; omega),
            List.getElem_set_self]
          congr 1
          exact sccStackFrames_congr c sn.val sn.val (si.val.set top.val i2) si.val top.val
            (fun _ _ => rfl) (fun k hk => by
              rw [getElem!_pos (si.val.set top.val i2) k (by rw [List.length_set]; omega),
                getElem!_pos si.val k (by omega)]
              exact List.getElem_set_ne (by omega : top.val ≠ k) _)
        have hv_lt_n : v_nbr < n := by
          have hb := hedge_bnd (si.val[top.val]).val (by simpa [c, slicesToCsr] using hidx_lt_edges)
          have hv_eq_edge : v_nbr.val = edges.val[(si.val[top.val]).val]'hidx_lt_edges :=
            congrArg (fun z : Std.Usize => z.val) hv_nbr
          simp only [slicesToCsr] at hb
          rw [getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; exact (hidx_lt_edges : (si.val[top.val]).val < edges.val.length))] at hb
          simp only [List.size_toArray, List.getElem_toArray, List.getElem_map] at hb
          change v_nbr.val < n.val
          omega
        simp only [hv_lt_n, ↓reduceIte]
        have hv_live_len : v_nbr.val < live.length := by
          change v_nbr.val < live.val.length
          have : v_nbr.val < n.val := hv_lt_n
          omega
        apply WP.spec_bind (Slice.index_usize_spec live v_nbr hv_live_len)
        intro b_live hb_live
        have hc_live_v : c.toGraph.live v_nbr.val = b_live := by
          simp only [c, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, List.size_toArray,
            List.getElem_toArray]
          split
          · exact hb_live.symm
          · have : v_nbr.val < live.val.length := hv_live_len; omega
        have hskip_post : (c.toGraph.live v_nbr.val && !visitedFn v v_nbr.val) = false →
            inv (v, f, sn, si1, s) ∧ measure (v, f, sn, si1, s) < measure (v, f, sn, si, s) := by
          intro hcond_f
          refine ⟨⟨hinv_inc, ?_⟩, ?_⟩
          · intro g_f hg_f
            have hf_step := hcur_t (g_f + 1) (by
              rw [hsf_before]
              rw [hsf_after] at hg_f
              simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hg_f ⊢
              omega)
            rw [hsf_before] at hf_step
            simp only [postorderDfsLoop, hcond_f, Bool.false_eq_true, ↓reduceIte] at hf_step
            rw [← hsf_after] at hf_step
            exact hf_step
          · dsimp only [measure]
            rw [hsi1_eq, alloc.vec.Vec.set_val_eq]
            omega
        by_cases hb_true : b_live = true
        · simp only [hb_true, ↓reduceIte]
          have hvis_len := hcur.vis_len
          have hv_vis_len : v_nbr.val < v.length := by
            change v_nbr.val < v.val.length
            have : v_nbr.val < n.val := hv_lt_n
            omega
          apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v v_nbr hv_vis_len)
          intro b_vis hb_vis
          by_cases hb_vis_true : b_vis = true
          · simp only [hb_vis_true, ↓reduceIte]
            change ok (cont (v, f, sn, si1, s)) ⦃ _ ⦄
            rw [WP.spec_ok]
            have hvis_len := hcur.vis_len
            have hv_vis_t : visitedFn v v_nbr.val = true := by
              dsimp [visitedFn]; split_ifs with h; rw [← hb_vis, hb_vis_true]; exact absurd hv_vis_len h
            exact hskip_post (by simp [hc_live_v, hb_true, hv_vis_t])
          · simp only [hb_vis_true, Bool.false_eq_true, ↓reduceIte]
            have hvis_len := hcur.vis_len
            have hb_vis_false : v.val[v_nbr.val] = false := by
              have h1 : b_vis = false := Bool.eq_false_iff.mpr hb_vis_true
              simpa [h1] using hb_vis.symm
            have hv_not_vis : visitedFn v v_nbr.val = false := by
              dsimp [visitedFn]; split_ifs with h; exact hb_vis_false; exact absurd hv_vis_len h
            have hv_not_f : ∀ y ∈ f.val, y.val ≠ v_nbr.val := by
              intro y hy heq
              have ht := (hcur.vis_iff v_nbr.val).mpr (Or.inl ⟨y, hy, heq⟩)
              rw [hv_not_vis] at ht
              contradiction
            have hv_not_sn : ∀ y ∈ sn.val.take s.val, y.val ≠ v_nbr.val := by
              intro y hy heq
              have ht := (hcur.vis_iff v_nbr.val).mpr (Or.inr ⟨y, hy, heq⟩)
              rw [hv_not_vis] at ht
              contradiction
            have hct_lt : countTrue v.val < live.val.length := by
              have h1 : countTrue (v.val.set v_nbr.val true) = countTrue v.val + 1 :=
                countTrue_set_true_of_false v.val v_nbr.val (by omega) hb_vis_false
              have h2 := countTrue_le_length (v.val.set v_nbr.val true)
              rw [List.length_set, hcur.vis_len] at h2
              omega
            have hs_lt_n : s.val < live.val.length := by omega
            apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v v_nbr hv_vis_len)
            rintro ⟨_, v_back⟩ ⟨_, hv_back⟩
            have hsn_len := hcur.sn_len
            have hs_sn : s.val < sn.length := by change s.val < sn.val.length; omega
            apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec sn s hs_sn)
            rintro ⟨_, sn_back⟩ ⟨_, hsn_back⟩
            have hv_off : v_nbr.val < offsets.length := by
              change v_nbr.val < offsets.val.length
              have : v_nbr.val < n.val := hv_lt_n
              omega
            apply WP.spec_bind (Slice.index_usize_spec offsets v_nbr hv_off)
            intro i3 hi3
            have hs_si1 : s.val < si1.length := by
              change s.val < si1.val.length
              rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set]
              omega
            apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si1 s hs_si1)
            rintro ⟨_, si_back⟩ ⟨_, hsi1_back⟩
            have hsp1_spec : s + 1#usize ⦃ sp1 => sp1.val = s.val + 1 ⦄ := by
              have hmax : live.val.length ≤ Usize.max := live.property
              step; omega
            apply WP.spec_bind hsp1_spec
            intro sp1 hsp1_eq
            let v1 := v_back true
            let sn1 := sn_back v_nbr
            let si2 := si_back i3
            have hv1_eq : v1 = v.set v_nbr true := congrFun hv_back true
            have hsn1_eq : sn1 = sn.set s v_nbr := congrFun hsn_back v_nbr
            have hsi2_eq : si2 = si1.set s i3 := congrFun hsi1_back i3
            change ok (cont (v1, f, sn1, si2, sp1)) ⦃ _ ⦄
            rw [WP.spec_ok]
            have hct1 : countTrue v1.val = countTrue v.val + 1 := by
              rw [hv1_eq, alloc.vec.Vec.set_val_eq]
              exact countTrue_set_true_of_false v.val v_nbr.val (by omega) hb_vis_false
            have htake_sn1 : sn1.val.take sp1.val = sn.val.take s.val ++ [v_nbr] := by
              rw [hsn1_eq, alloc.vec.Vec.set_val_eq, hsp1_eq,
                List.take_succ_eq_append_getElem (by simp; omega),
                List.take_set_of_le (Nat.le_refl s.val), List.getElem_set_self]
            have hv_not_take_s : v_nbr ∉ sn.val.take s.val := by
              intro hm
              exact hv_not_sn v_nbr hm rfl
            have hinv_push : SccFinishInnerInv live v1 f sn1 si2 sp1 := by
              refine ⟨?_, ?_, ?_, ?_, hcur.fin_live, hcur.fin_nodup, ?_, ?_, ?_, ?_⟩
              · rw [hv1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.vis_len]
              · rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.sn_len]
              · rw [hsi2_eq, alloc.vec.Vec.set_val_eq, List.length_set, hsi1_eq,
                  alloc.vec.Vec.set_val_eq, List.length_set, hcur.si_len]
              · rw [hct1, hsp1_eq]; have := hcur.count_eq; omega
              · rw [htake_sn1]
                exact List.nodup_append.mpr ⟨hcur.stack_nodup, List.nodup_singleton _,
                  fun a ha b hb hab => by simp at hb; subst hb hab; exact hv_not_take_s ha⟩
              · intro x hx hm
                rw [htake_sn1] at hm
                rcases List.mem_append.mp hm with h1 | h2
                · exact hcur.disj x hx h1
                · simp only [List.mem_singleton] at h2; subst h2
                  exact hv_not_f x hx rfl
              · intro x
                rw [hv1_eq, visitedFn_set_eq (by omega), htake_sn1]
                by_cases hxv : x = v_nbr.val
                · subst hxv
                  simp only [↓reduceIte, true_iff]
                  exact Or.inr ⟨v_nbr, List.mem_append.mpr (Or.inr List.mem_cons_self), rfl⟩
                · simp only [hxv, ↓reduceIte, hcur.vis_iff x]
                  constructor
                  · rintro (h | ⟨y, hy, rfl⟩)
                    · exact Or.inl h
                    · exact Or.inr ⟨y, List.mem_append.mpr (Or.inl hy), rfl⟩
                  · rintro (h | ⟨y, hy, rfl⟩)
                    · exact Or.inl h
                    · rcases List.mem_append.mp hy with h1 | h2
                      · exact Or.inr ⟨y, h1, rfl⟩
                      · simp only [List.mem_singleton] at h2; subst h2; exact absurd rfl hxv
              · intro k hk
                have hk_sn1 : k < sn1.val.length := by
                  rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set]; omega
                change (sn1.val[k]'hk_sn1).val < live.val.length ∧
                  live.val[(sn1.val[k]'hk_sn1).val]! = true
                by_cases hks : k = s.val
                · subst hks
                  have hsn1_s : sn1.val[s.val]'hk_sn1 = v_nbr := by
                    simp [hsn1_eq, alloc.vec.Vec.set_val_eq]
                  have : v_nbr.val < n.val := hv_lt_n
                  rw [hsn1_s, getElem!_pos live.val v_nbr.val (by omega), ← hb_live, hb_true]
                  exact ⟨by omega, rfl⟩
                · have hk_sn : k < sn.val.length := by omega
                  have hsn1_k : sn1.val[k]'hk_sn1 = sn.val[k]'hk_sn := by
                    simp [hsn1_eq, alloc.vec.Vec.set_val_eq, List.getElem_set_ne (Ne.symm hks)]
                  rw [hsn1_k]
                  exact hcur.frames_live k (by omega)
            have hsf_push : sccStackFrames c sn1.val si2.val sp1.val =
                (v_nbr.val, c.toGraph.neighbors v_nbr.val) :: sccStackFrames c sn.val si1.val s.val := by
              rw [hsp1_eq, sccStackFrames_succ, hsn1_eq, hsi2_eq,
                alloc.vec.Vec.set_val_eq, alloc.vec.Vec.set_val_eq,
                getElem!_pos (sn.val.set s.val v_nbr) s.val (by simp; omega),
                getElem!_pos (si1.val.set s.val i3) s.val (by simp; omega),
                List.getElem_set_self, List.getElem_set_self]
              have hi3_val : i3.val = c.offsets[v_nbr.val]! := by
                simp only [c, slicesToCsr]
                rw [getElem!_pos (offsets.val.map (·.val)).toArray v_nbr.val
                  (by rw [List.size_toArray, List.length_map]; have : v_nbr.val < n.val := hv_lt_n; omega)]
                simp only [List.getElem_toArray, List.getElem_map]
                exact congrArg (fun z : Std.Usize => z.val) hi3
              have hnbr_eq : sliceList c.edges i3.val (c.offsets[v_nbr.val + 1]!) =
                  c.toGraph.neighbors v_nbr.val := by
                rw [hi3_val]
                simp only [c, CsrGraph.toGraph, CsrGraph.neighborsFn, slicesToCsr,
                  List.size_toArray, List.length_map]
                split
                · rw [getElem!_pos (offsets.val.map (·.val)).toArray v_nbr.val
                      (by rw [List.size_toArray, List.length_map]; have : v_nbr.val < n.val := hv_lt_n; omega),
                    getElem!_pos (offsets.val.map (·.val)).toArray (v_nbr.val + 1)
                      (by rw [List.size_toArray, List.length_map]; have : v_nbr.val < n.val := hv_lt_n; omega)]
                · have : v_nbr.val < n.val := hv_lt_n; omega
              rw [hnbr_eq]
              congr 1
              have hsi1_len : si1.val.length = live.val.length := by
                rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hsi_len]
              exact sccStackFrames_congr c (sn.val.set s.val v_nbr) sn.val (si1.val.set s.val i3) si1.val s.val
                (fun k hk => by
                  rw [getElem!_pos (sn.val.set s.val v_nbr) k (by rw [List.length_set]; omega),
                    getElem!_pos sn.val k (by omega)]
                  exact List.getElem_set_ne (by omega : s.val ≠ k) _)
                (fun k hk => by
                  rw [getElem!_pos (si1.val.set s.val i3) k (by rw [List.length_set]; omega),
                    getElem!_pos si1.val k (by omega)]
                  exact List.getElem_set_ne (by omega : s.val ≠ k) _)
            refine ⟨⟨hinv_push, ?_⟩, ?_⟩
            · intro g_f hg_f
              have hc_v : c.toGraph.live v_nbr.val = true := by rw [hc_live_v, hb_true]
              have hc_cond : (c.toGraph.live v_nbr.val && !visitedFn v v_nbr.val) = true := by
                simp [hc_v, hv_not_vis]
              have hc_uc := unvisitedCost_set_true c.toGraph (visitedFn v)
                (hwf.1 v_nbr.val hc_v) hv_not_vis
              have hv1_fn : visitedFn v1 = fun x => if x = v_nbr.val then true else visitedFn v x := by
                funext x; rw [hv1_eq, visitedFn_set_eq (by omega)]
              have hf_step := hcur_t (g_f + 2) (by
                rw [hsf_before, ← hc_uc]
                rw [hsf_push, hsf_after, hv1_fn] at hg_f
                simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hg_f ⊢
                omega)
              rw [hsf_before] at hf_step
              simp only [postorderDfsLoop, hc_cond, ↓reduceIte] at hf_step
              rw [← hv1_fn, ← hsf_after, ← hsf_push] at hf_step
              rw [postorderDfsLoop_fuel_irrel hwf (g_f + 1) g_f _ _ _ (by omega) hg_f] at hf_step
              exact hf_step
            · dsimp only [measure]
              have htop_eq' : top.val = s.val - 1 := by omega
              have hpush_rem := sccStackRemEdges_set_top_and_push edges.val.length si.val s.val i2 i3
                hs_val_pos (by omega) (by simp only [← htop_eq']; omega) (by simp only [← htop_eq']; exact hi2_eq)
              have htop_eq'' : s.val - 1 = top.val := by omega
              rw [htop_eq''] at hpush_rem
              have hsi2_val : si2.val = (si.val.set top.val i2).set s.val i3 := by
                rw [hsi2_eq, alloc.vec.Vec.set_val_eq, hsi1_eq, alloc.vec.Vec.set_val_eq]
              rw [hct1, hsi2_val, hsp1_eq]
              have hrem_new_le : sccStackRemEdges edges.val.length ((si.val.set top.val i2).set s.val i3) (s.val + 1) ≤
                  sccStackRemEdges edges.val.length si.val s.val + edges.val.length := by omega
              have hmul : (live.val.length - (countTrue v.val + 1)) * (edges.val.length + 2) +
                  (edges.val.length + 2) =
                  (live.val.length - countTrue v.val) * (edges.val.length + 2) := by
                have : live.val.length - countTrue v.val =
                    (live.val.length - (countTrue v.val + 1)) + 1 := by omega
                rw [this, Nat.add_mul, Nat.one_mul]
              omega
        · simp only [hb_true, Bool.false_eq_true, ↓reduceIte]
          change ok (cont (v, f, sn, si1, s)) ⦃ _ ⦄
          rw [WP.spec_ok]
          have hbf : b_live = false := Bool.eq_false_iff.mpr hb_true
          exact hskip_post (by simp [hc_live_v, hbf])
      · simp only [hidx_end, ↓reduceIte]
        apply WP.spec_bind (alloc.vec.Vec.push_spec f (sn.val[top.val]) hf_lt_max)
        intro f1 hf1
        change ok (cont (v, f1, sn, si, top)) ⦃ _ ⦄
        rw [WP.spec_ok]
        exact hpop_post (by have : ¬ (si.val[top.val]).val < end_e.val := hidx_end; omega) f1
          (by simpa using hf1)
    · simp only [hs_pos, ↓reduceIte, WP.spec_ok]
      have hs0 : s = 0#usize := by scalar_tac
      subst hs0
      have hstack_nil : sccStackFrames c sn.val si.val (0#usize).val = [] := by simp [sccStackFrames]
      have hspec := hcur_t (unvisitedCost c.toGraph (visitedFn v)) (by
        rw [hstack_nil]; simp [stackCost])
      rw [hstack_nil] at hspec
      have h0 : postorderDfsLoop c.toGraph (unvisitedCost c.toGraph (visitedFn v)) (visitedFn v) [] (f.val.map (·.val)) =
          (visitedFn v, f.val.map (·.val)) := by
        cases huc : unvisitedCost c.toGraph (visitedFn v) <;> simp [postorderDfsLoop]
      rw [h0] at hspec
      refine ⟨hcur, fun x => congrFun (congrArg Prod.fst hspec) x, congrArg Prod.snd hspec⟩
  · exact ⟨hinv, htarget⟩

private theorem scc_finish_outer_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (vis : alloc.vec.Vec Bool) (fin stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (start : Std.Usize)
    (hstart : start.val ≤ live.val.length)
    (hinv : SccFinishInnerInv live vis fin stackNode stackIdx 0#usize) :
    scc_finish_order_csr_loop0 offsets edges live n vis fin stackNode stackIdx start ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, f, sn, si, st) =>
      SccFinishInnerInv live v f sn si 0#usize ∧ st.val ≤ live.val.length
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, _, st) => live.val.length - st.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup)
    (fun (v, f, sn, si, st) =>
      scc_finish_order_csr_loop0.body offsets edges live n v f sn si st)
    (vis, fin, stackNode, stackIdx, start)
  apply hloop
  · rintro ⟨v, f, sn, si, st⟩ ⟨hcur, hst_le⟩
    unfold scc_finish_order_csr_loop0.body
    by_cases hst_lt : st < n
    · simp only [hst_lt, ↓reduceIte]
      have hst_lt_val : st.val < live.val.length := by
        have : st.val < n.val := hst_lt; omega
      have hvis_len := hcur.vis_len
      have hsn_len := hcur.sn_len
      have hsi_len := hcur.si_len
      have hst_live : st.val < live.length := by
        change st.val < live.val.length; exact hst_lt_val
      have hst1_spec : st + 1#usize ⦃ st1 => st1.val = st.val + 1 ⦄ := by
        have hmax : live.val.length ≤ Usize.max := live.property
        step; omega
      apply WP.spec_bind (Slice.index_usize_spec live st hst_live)
      intro b_live hb_live
      by_cases hb_true : b_live = true
      · simp only [hb_true, ↓reduceIte]
        have hst_vis : st.val < v.length := by
          change st.val < v.val.length
          have : st.val < n.val := hst_lt
          omega
        simp only [alloc.vec.Vec.index_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v st hst_vis)
        intro b_vis hb_vis
        by_cases hb_vis_true : b_vis = true
        · simp only [hb_vis_true, ↓reduceIte]
          apply WP.spec_bind hst1_spec
          intro st1 hst1_eq
          change ok (cont (v, f, sn, si, st1)) ⦃ _ ⦄
          rw [WP.spec_ok]
          refine ⟨⟨hcur, by omega⟩, ?_⟩
          dsimp only [measure]; omega
        · simp only [hb_vis_true, Bool.false_eq_true, ↓reduceIte]
          have hb_vis_false : v.val[st.val] = false := by
            have h1 : b_vis = false := Bool.eq_false_iff.mpr hb_vis_true
            simpa [h1] using hb_vis.symm
          have hst_not_vis : visitedFn v st.val = false := by
            dsimp [visitedFn]; split_ifs with h; exact hb_vis_false; exact absurd hst_vis h
          have hst_not_f : ∀ y ∈ f.val, y.val ≠ st.val := by
            intro y hy heq
            have ht := (hcur.vis_iff st.val).mpr (Or.inl ⟨y, hy, heq⟩)
            rw [hst_not_vis] at ht
            contradiction
          simp only [alloc.vec.Vec.index_mut_slice_index]
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v st hst_vis)
          rintro ⟨_, v_back⟩ ⟨_, hv_back⟩
          have h0_sn : (0#usize).val < sn.length := by
            change 0 < sn.val.length
            have : st.val < n.val := hst_lt
            omega
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec sn 0#usize h0_sn)
          rintro ⟨_, sn_back⟩ ⟨_, hsn_back⟩
          have hst_off : st.val < offsets.length := by
            change st.val < offsets.val.length
            have : st.val < n.val := hst_lt
            omega
          apply WP.spec_bind (Slice.index_usize_spec offsets st hst_off)
          intro i0 _
          have h0_si : (0#usize).val < si.length := by
            change 0 < si.val.length
            have : st.val < n.val := hst_lt
            omega
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si 0#usize h0_si)
          rintro ⟨_, si_back⟩ ⟨_, hsi_back⟩
          let v1 := v_back true
          let sn1 := sn_back st
          let si1 := si_back i0
          have hv1_eq : v1 = v.set st true := congrFun hv_back true
          have hsn1_eq : sn1 = sn.set 0#usize st := congrFun hsn_back st
          have hsi1_eq : si1 = si.set 0#usize i0 := congrFun hsi_back i0
          have hct1 : countTrue v1.val = countTrue v.val + 1 := by
            rw [hv1_eq, alloc.vec.Vec.set_val_eq]
            exact countTrue_set_true_of_false v.val st.val (by omega) hb_vis_false
          have htake1 : sn1.val.take 1 = [st] := by
            rw [hsn1_eq, alloc.vec.Vec.set_val_eq]
            apply List.ext_getElem (by simp; omega)
            intro k hk1 hk2
            simp only [List.length_take] at hk1
            have hk0 : k = 0 := by omega
            subst hk0
            simp
          have hinv_root : SccFinishInnerInv live v1 f sn1 si1 1#usize := by
            refine ⟨?_, ?_, ?_, ?_, hcur.fin_live, hcur.fin_nodup, ?_, ?_, ?_, ?_⟩
            · rw [hv1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.vis_len]
            · rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.sn_len]
            · rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.si_len]
            · rw [hct1]
              have hct_eq := hcur.count_eq
              rw [show (0#usize).val = 0 from rfl] at hct_eq
              rw [show (1#usize).val = 1 from rfl]
              omega
            · simp only [show (1#usize).val = 1 from rfl, htake1]; exact List.nodup_singleton _
            · intro x hx hm
              simp only [show (1#usize).val = 1 from rfl, htake1, List.mem_singleton] at hm; subst hm
              exact hst_not_f x hx rfl
            · intro x
              rw [hv1_eq, visitedFn_set_eq (by omega)]
              by_cases hxst : x = st.val
              · subst hxst; simp [show (1#usize).val = 1 from rfl, htake1]
              · simp only [hxst, ↓reduceIte, hcur.vis_iff x, show (1#usize).val = 1 from rfl, htake1,
                  show (0#usize).val = 0 from rfl, List.take_zero, List.not_mem_nil, false_and,
                  exists_false, or_false, List.mem_singleton]
                exact ⟨fun h => Or.inl h,
                  fun h => h.elim id (fun ⟨y, hy, heq⟩ => absurd (hy ▸ heq).symm hxst)⟩
            · intro k hk
              have hk0 : k = 0 := by change k < 1 at hk; omega
              subst hk0
              have hk_sn1 : 0 < sn1.val.length := by
                rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set]; omega
              change (sn1.val[0]'hk_sn1).val < live.val.length ∧
                live.val[(sn1.val[0]'hk_sn1).val]! = true
              have hsn0 : sn1.val[0]'hk_sn1 = st := by
                simp [hsn1_eq, alloc.vec.Vec.set_val_eq, show (0#usize).val = 0 from rfl]
              rw [hsn0, getElem!_pos live.val st.val (by omega), ← hb_live, hb_true]
              exact ⟨by omega, rfl⟩
          apply WP.spec_bind (scc_finish_inner_total offsets edges live n hn hoff v1 f sn1 si1 1#usize hinv_root)
          rintro ⟨v2, f1, sn2, si2⟩ ⟨hinv2, _⟩
          apply WP.spec_bind hst1_spec
          intro st1 hst1_eq
          change ok (cont (v2, f1, sn2, si2, st1)) ⦃ _ ⦄
          rw [WP.spec_ok]
          refine ⟨⟨hinv2, by omega⟩, ?_⟩
          dsimp only [measure]; omega
      · simp only [hb_true, Bool.false_eq_true, ↓reduceIte]
        apply WP.spec_bind hst1_spec
        intro st1 hst1_eq
        change ok (cont (v, f, sn, si, st1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        refine ⟨⟨hcur, by omega⟩, ?_⟩
        dsimp only [measure]; omega
    · simp only [hst_lt, ↓reduceIte, WP.spec_ok]
      have hf_le : f.val.length ≤ live.val.length := by
        have := hcur.count_eq
        have := countTrue_le_length v.val
        rw [hcur.vis_len] at this
        omega
      exact ⟨hf_le, hcur.fin_live, hcur.fin_nodup⟩
  · exact ⟨hinv, hstart⟩

private theorem scc_finish_outer_refines
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (vis : alloc.vec.Vec Bool) (fin stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (start : Std.Usize)
    (hstart : start.val ≤ live.val.length)
    (hinv : SccFinishInnerInv live vis fin stackNode stackIdx 0#usize) :
    scc_finish_order_csr_loop0 offsets edges live n vis fin stackNode stackIdx start ⦃ res =>
      res.val.map (·.val) =
        (finishOrderAux (slicesToCsr offsets edges live).toGraph (visitedFn vis)
          (fin.val.map (·.val)) (List.range' start.val (live.val.length - start.val))).2 ⦄ := by
  let c := slicesToCsr offsets edges live
  have hwf : c.toGraph.WellFormed := CsrGraph.toGraph_wellFormed hc
  let target :=
    (finishOrderAux c.toGraph (visitedFn vis) (fin.val.map (·.val))
      (List.range' start.val (live.val.length - start.val))).2
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, f, sn, si, st) =>
      SccFinishInnerInv live v f sn si 0#usize ∧ st.val ≤ live.val.length ∧
      (finishOrderAux c.toGraph (visitedFn v) (f.val.map (·.val))
        (List.range' st.val (live.val.length - st.val))).2 = target
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, _, _, st) => live.val.length - st.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.map (·.val) = target)
    (fun (v, f, sn, si, st) =>
      scc_finish_order_csr_loop0.body offsets edges live n v f sn si st)
    (vis, fin, stackNode, stackIdx, start)
  apply hloop
  · rintro ⟨v, f, sn, si, st⟩ ⟨hcur, hst_le, hcur_t⟩
    unfold scc_finish_order_csr_loop0.body
    by_cases hst_lt : st < n
    · simp only [hst_lt, ↓reduceIte]
      have hst_lt_val : st.val < live.val.length := by
        have : st.val < n.val := hst_lt; omega
      have hvis_len := hcur.vis_len
      have hsn_len := hcur.sn_len
      have hsi_len := hcur.si_len
      have hst_live : st.val < live.length := by
        change st.val < live.val.length; exact hst_lt_val
      have hst_lt_len : st.val < live.val.length := by
        have : st.val < n.val := hst_lt; omega
      have hrange_eq : List.range' st.val (live.val.length - st.val) =
          st.val :: List.range' (st.val + 1) (live.val.length - (st.val + 1)) := by
        have hdiff : live.val.length - st.val = (live.val.length - (st.val + 1)) + 1 := by omega
        rw [hdiff, List.range'_succ]
      have hst1_spec : st + 1#usize ⦃ st1 => st1.val = st.val + 1 ⦄ := by
        have hmax : live.val.length ≤ Usize.max := live.property
        step; omega
      apply WP.spec_bind (Slice.index_usize_spec live st hst_live)
      intro b_live hb_live
      have hc_live_st : c.toGraph.live st.val = b_live := by
        simp only [c, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, List.size_toArray,
          List.getElem_toArray]
        split
        · exact hb_live.symm
        · omega
      by_cases hb_true : b_live = true
      · simp only [hb_true, ↓reduceIte]
        have hst_vis : st.val < v.length := by
          change st.val < v.val.length
          omega
        simp only [alloc.vec.Vec.index_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v st hst_vis)
        intro b_vis hb_vis
        by_cases hb_vis_true : b_vis = true
        · simp only [hb_vis_true, ↓reduceIte]
          apply WP.spec_bind hst1_spec
          intro st1 hst1_eq
          change ok (cont (v, f, sn, si, st1)) ⦃ _ ⦄
          rw [WP.spec_ok]
          have hst_vis_t : visitedFn v st.val = true := by
            dsimp [visitedFn]; split_ifs with h; rw [← hb_vis, hb_vis_true]; exact absurd hst_vis h
          have haux_step :
              (finishOrderAux c.toGraph (visitedFn v) (f.val.map (·.val))
                (List.range' st1.val (live.val.length - st1.val))).2 = target := by
            rw [← hcur_t, hrange_eq]
            simp [finishOrderAux, hc_live_st, hb_true, hst_vis_t, hst1_eq]
          refine ⟨⟨hcur, by omega, haux_step⟩, ?_⟩
          dsimp only [measure]; omega
        · simp only [hb_vis_true, Bool.false_eq_true, ↓reduceIte]
          have hb_vis_false : v.val[st.val] = false := by
            have h1 : b_vis = false := Bool.eq_false_iff.mpr hb_vis_true
            simpa [h1] using hb_vis.symm
          have hst_not_vis : visitedFn v st.val = false := by
            dsimp [visitedFn]; split_ifs with h; exact hb_vis_false; exact absurd hst_vis h
          have hst_not_f : ∀ y ∈ f.val, y.val ≠ st.val := by
            intro y hy heq
            have ht := (hcur.vis_iff st.val).mpr (Or.inl ⟨y, hy, heq⟩)
            rw [hst_not_vis] at ht
            contradiction
          simp only [alloc.vec.Vec.index_mut_slice_index]
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v st hst_vis)
          rintro ⟨_, v_back⟩ ⟨_, hv_back⟩
          have h0_sn : (0#usize).val < sn.length := by
            change 0 < sn.val.length; omega
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec sn 0#usize h0_sn)
          rintro ⟨_, sn_back⟩ ⟨_, hsn_back⟩
          have hst_off : st.val < offsets.length := by
            change st.val < offsets.val.length; omega
          apply WP.spec_bind (Slice.index_usize_spec offsets st hst_off)
          intro i0 hi0
          have h0_si : (0#usize).val < si.length := by
            change 0 < si.val.length; omega
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si 0#usize h0_si)
          rintro ⟨_, si_back⟩ ⟨_, hsi_back⟩
          let v1 := v_back true
          let sn1 := sn_back st
          let si1 := si_back i0
          have hv1_eq : v1 = v.set st true := congrFun hv_back true
          have hsn1_eq : sn1 = sn.set 0#usize st := congrFun hsn_back st
          have hsi1_eq : si1 = si.set 0#usize i0 := congrFun hsi_back i0
          have hct1 : countTrue v1.val = countTrue v.val + 1 := by
            rw [hv1_eq, alloc.vec.Vec.set_val_eq]
            exact countTrue_set_true_of_false v.val st.val (by omega) hb_vis_false
          have htake1 : sn1.val.take 1 = [st] := by
            rw [hsn1_eq, alloc.vec.Vec.set_val_eq]
            apply List.ext_getElem (by simp; omega)
            intro k hk1 hk2
            simp only [List.length_take] at hk1
            have hk0 : k = 0 := by omega
            subst hk0
            simp
          have hinv_root : SccFinishInnerInv live v1 f sn1 si1 1#usize := by
            refine ⟨?_, ?_, ?_, ?_, hcur.fin_live, hcur.fin_nodup, ?_, ?_, ?_, ?_⟩
            · rw [hv1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.vis_len]
            · rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.sn_len]
            · rw [hsi1_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.si_len]
            · rw [hct1]
              have hct_eq := hcur.count_eq
              rw [show (0#usize).val = 0 from rfl] at hct_eq
              rw [show (1#usize).val = 1 from rfl]
              omega
            · simp only [show (1#usize).val = 1 from rfl, htake1]; exact List.nodup_singleton _
            · intro x hx hm
              simp only [show (1#usize).val = 1 from rfl, htake1, List.mem_singleton] at hm; subst hm
              exact hst_not_f x hx rfl
            · intro x
              rw [hv1_eq, visitedFn_set_eq (by omega)]
              by_cases hxst : x = st.val
              · subst hxst; simp [show (1#usize).val = 1 from rfl, htake1]
              · simp only [hxst, ↓reduceIte, hcur.vis_iff x, show (1#usize).val = 1 from rfl, htake1,
                  show (0#usize).val = 0 from rfl, List.take_zero, List.not_mem_nil, false_and,
                  exists_false, or_false, List.mem_singleton]
                exact ⟨fun h => Or.inl h,
                  fun h => h.elim id (fun ⟨y, hy, heq⟩ => absurd (hy ▸ heq).symm hxst)⟩
            · intro k hk
              have hk0 : k = 0 := by change k < 1 at hk; omega
              subst hk0
              have hk_sn1 : 0 < sn1.val.length := by
                rw [hsn1_eq, alloc.vec.Vec.set_val_eq, List.length_set]; omega
              change (sn1.val[0]'hk_sn1).val < live.val.length ∧
                live.val[(sn1.val[0]'hk_sn1).val]! = true
              have hsn0 : sn1.val[0]'hk_sn1 = st := by
                simp [hsn1_eq, alloc.vec.Vec.set_val_eq, show (0#usize).val = 0 from rfl]
              rw [hsn0, getElem!_pos live.val st.val (by omega), ← hb_live, hb_true]
              exact ⟨by omega, rfl⟩
          have hc_off_len : c.offsets.size = live.val.length + 1 := by
            simpa [c, slicesToCsr] using hc.1
          have hsf_root : sccStackFrames c sn1.val si1.val (1#usize).val =
              [(st.val, c.toGraph.neighbors st.val)] := by
            have hsn0 : sn1.val[0]! = st := by
              rw [hsn1_eq, alloc.vec.Vec.set_val_eq, getElem!_pos _ _ (by simp; omega)]
              simp [show (0#usize).val = 0 from rfl]
            have hsi0 : si1.val[0]! = i0 := by
              rw [hsi1_eq, alloc.vec.Vec.set_val_eq, getElem!_pos _ _ (by simp; omega)]
              simp [show (0#usize).val = 0 from rfl]
            rw [show (1#usize).val = 0 + 1 by rfl, sccStackFrames_succ,
              show sccStackFrames c sn1.val si1.val 0 = [] by simp [sccStackFrames],
              hsn0, hsi0]
            have hi0_val : i0.val = c.offsets[st.val]! := by
              simp only [c, slicesToCsr]
              rw [getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; omega)]
              simp only [List.getElem_toArray, List.getElem_map]
              exact congrArg (fun z : Std.Usize => z.val) hi0
            have hnbr_eq : sliceList c.edges i0.val (c.offsets[st.val + 1]!) =
                c.toGraph.neighbors st.val := by
              rw [hi0_val]
              simp only [c, CsrGraph.toGraph, CsrGraph.neighborsFn, slicesToCsr,
                List.size_toArray, List.length_map]
              split
              · rw [getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; omega),
                  getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; omega)]
              · omega
            rw [hnbr_eq]
          let inner_target :=
            postorderDfsLoop c.toGraph (dfsFuel c.toGraph) (visitedFn v1)
              [(st.val, c.toGraph.neighbors st.val)] (f.val.map (·.val))
          have hinner_target : ∀ g_f,
              unvisitedCost c.toGraph (visitedFn v1) +
                stackCost (sccStackFrames c sn1.val si1.val (1#usize).val) ≤ g_f →
              postorderDfsLoop c.toGraph g_f (visitedFn v1)
                (sccStackFrames c sn1.val si1.val (1#usize).val) (f.val.map (·.val)) =
                inner_target := by
            intro g_f hg_f
            rw [hsf_root] at hg_f ⊢
            apply postorderDfsLoop_fuel_irrel hwf g_f (dfsFuel c.toGraph) _ _ _ hg_f
            have huc := unvisitedCost_set_true c.toGraph (visitedFn v)
              (hwf.1 st.val (by rw [hc_live_st, hb_true])) hst_not_vis
            have hle := unvisitedCost_le_dfsFuel c.toGraph (visitedFn v)
            have hv1_fn : visitedFn v1 = fun x => if x = st.val then true else visitedFn v x := by
              funext x; rw [hv1_eq, visitedFn_set_eq (by omega)]
            rw [hv1_fn]
            simp only [stackCost, List.map_cons, List.map_nil, List.sum_cons, List.sum_nil]
            omega
          apply WP.spec_bind
            (scc_finish_inner_refines offsets edges live n hn hoff hc v1 f sn1 si1 1#usize
              hinv_root inner_target hinner_target)
          rintro ⟨v2, f1, sn2, si2⟩ ⟨hinv2, hv2_eq, hf1_eq⟩
          apply WP.spec_bind hst1_spec
          intro st1 hst1_eq
          change ok (cont (v2, f1, sn2, si2, st1)) ⦃ _ ⦄
          rw [WP.spec_ok]
          have haux_step :
              (finishOrderAux c.toGraph (visitedFn v2) (f1.val.map (·.val))
                (List.range' st1.val (live.val.length - st1.val))).2 = target := by
            have hv1_fn : visitedFn v1 = fun x => if x = st.val then true else visitedFn v x := by
              funext x; rw [hv1_eq, visitedFn_set_eq (by omega)]
            have hfun2 : visitedFn v2 = inner_target.1 := funext hv2_eq
            rw [← hcur_t, hrange_eq]
            simp only [finishOrderAux, hc_live_st, hb_true, hst_not_vis, Bool.not_false,
              Bool.and_self, ↓reduceIte]
            rw [← hv1_fn]
            rw [hfun2, hf1_eq, hst1_eq]
          refine ⟨⟨hinv2, by omega, haux_step⟩, ?_⟩
          dsimp only [measure]; omega
      · simp only [hb_true, Bool.false_eq_true, ↓reduceIte]
        apply WP.spec_bind hst1_spec
        intro st1 hst1_eq
        change ok (cont (v, f, sn, si, st1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        have hbf : b_live = false := Bool.eq_false_iff.mpr hb_true
        have haux_step :
            (finishOrderAux c.toGraph (visitedFn v) (f.val.map (·.val))
              (List.range' st1.val (live.val.length - st1.val))).2 = target := by
          rw [← hcur_t, hrange_eq]
          simp [finishOrderAux, hc_live_st, hbf, hst1_eq]
        refine ⟨⟨hcur, by omega, haux_step⟩, ?_⟩
        dsimp only [measure]; omega
    · simp only [hst_lt, ↓reduceIte, WP.spec_ok]
      have hst_nlt : ¬ st.val < n.val := hst_lt
      have hst_eq : st.val = live.val.length := by omega
      rw [← hcur_t, hst_eq, Nat.sub_self, List.range'_zero]
      simp [finishOrderAux]
  · exact ⟨hinv, hstart, rfl⟩

private theorem scc_finish_init_inv (live : Slice Bool)
    (vis : alloc.vec.Vec Bool) (sn : alloc.vec.Vec Std.Usize)
    (hvis : vis.val = List.replicate live.val.length false)
    (hsn : sn.val = List.replicate live.val.length 0#usize) :
    SccFinishInnerInv live vis (alloc.vec.Vec.new Std.Usize) sn sn 0#usize where
  vis_len := by rw [hvis, List.length_replicate]
  sn_len := by rw [hsn, List.length_replicate]
  si_len := by rw [hsn, List.length_replicate]
  count_eq := by simp [hvis, countTrue_replicate_false, alloc.vec.Vec.new]
  fin_live := fun x hx => by simp [alloc.vec.Vec.new] at hx
  fin_nodup := by simp [alloc.vec.Vec.new]
  stack_nodup := by simp
  disj := fun x hx => by simp [alloc.vec.Vec.new] at hx
  vis_iff := by
    intro x
    simp [visitedFn, hvis, alloc.vec.Vec.new]
  frames_live := fun _ hk => by simp at hk

private theorem scc_finish_order_csr_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) :
    scc_finish_order_csr offsets edges live ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ := by
  unfold scc_finish_order_csr
  by_cases hi : Slice.len offsets ≤ Slice.len live
  · simp only [hi, ↓reduceIte, WP.spec_ok]
    simp [alloc.vec.Vec.new]
  · simp only [hi, ↓reduceIte]
    apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false (Slice.len live) rfl)
    intro vis ⟨hvis, _⟩
    apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneUsize 0#usize (Slice.len live) rfl)
    intro sn ⟨hsn, _⟩
    have hn : (Slice.len live).val = live.val.length := rfl
    have h_off : (Slice.len offsets).val = offsets.val.length := rfl
    have hoff : (Slice.len live).val < offsets.val.length := by
      have : ¬ (Slice.len offsets).val ≤ (Slice.len live).val := hi
      omega
    have hvis' : vis.val = List.replicate live.val.length false := by simpa [hn] using hvis
    have hsn' : sn.val = List.replicate live.val.length 0#usize := by simpa [hn] using hsn
    exact scc_finish_outer_total offsets edges live (Slice.len live) hn hoff vis
      (alloc.vec.Vec.new Std.Usize) sn sn 0#usize (Nat.zero_le _)
      (scc_finish_init_inv live vis sn hvis' hsn')

private theorem scc_finish_order_csr_refines_spec
    (offsets edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed) :
    scc_finish_order_csr offsets edges live ⦃ res =>
      res.val.map (·.val) = sccFinishOrder (slicesToCsr offsets edges live).toGraph ⦄ := by
  unfold scc_finish_order_csr
  have hn : (Slice.len live).val = live.val.length := rfl
  have h_off : (Slice.len offsets).val = offsets.val.length := rfl
  have hn_lt : ¬ Slice.len offsets ≤ Slice.len live := by
    have hc1 := hc.1
    simp only [slicesToCsr, List.size_toArray, List.length_map] at hc1
    change ¬ (Slice.len offsets).val ≤ (Slice.len live).val
    omega
  simp only [hn_lt, ↓reduceIte]
  apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false (Slice.len live) rfl)
  intro vis ⟨hvis, _⟩
  apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneUsize 0#usize (Slice.len live) rfl)
  intro sn ⟨hsn, _⟩
  have hoff : (Slice.len live).val < offsets.val.length := by
    have hc1 := hc.1
    simp only [slicesToCsr, List.size_toArray, List.length_map] at hc1
    omega
  have hvis' : vis.val = List.replicate live.val.length false := by simpa [hn] using hvis
  have hsn' : sn.val = List.replicate live.val.length 0#usize := by simpa [hn] using hsn
  have href := scc_finish_outer_refines offsets edges live (Slice.len live) hn hoff hc vis
    (alloc.vec.Vec.new Std.Usize) sn sn 0#usize (Nat.zero_le _)
    (scc_finish_init_inv live vis sn hvis' hsn')
  apply WP.spec_mono href
  intro res hres
  rw [hres]
  have hvis_fn : visitedFn vis = fun _ => false := by
    funext x
    simp only [visitedFn, hvis', List.length_replicate]
    split
    · simp
    · rfl
  have hfin_nil : (alloc.vec.Vec.new Std.Usize).val.map (·.val) = [] := by
    simp [alloc.vec.Vec.new]
  have hrange : List.range' (0#usize).val (live.val.length - (0#usize).val) =
      List.range (slicesToCsr offsets edges live).toGraph.nodeBound := by
    simp [CsrGraph.toGraph, slicesToCsr, List.range_eq_range']
  rw [hvis_fn, hfin_nil, hrange]
  rfl

/-! ### Pass 2 Helpers and Invariants (`scc_collect_components_csr`) -/

private structure SccCollectInnerInv (live : Slice Bool) (prevAss : Nat → Bool)
    (assigned : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize) : Prop where
  ass_len : assigned.val.length = live.val.length
  comp_live : ∀ x ∈ comp.val, x.val < live.val.length ∧ live.val[x.val]! = true
  comp_nodup : comp.val.Nodup
  comp_ass : ∀ x ∈ comp.val, x.val < assigned.val.length ∧ assigned.val[x.val]! = true
  comp_count : comp.val.length ≤ countTrue assigned.val
  ass_iff : ∀ x, visitedFn assigned x = true ↔ prevAss x = true ∨ ∃ y ∈ comp.val, y.val = x

private theorem scc_collect_loop2_spec
    (rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length) (prevAss : Nat → Bool)
    (assigned : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize)
    (ridx rend_e : Std.Usize)
    (hinv : SccCollectInnerInv live prevAss assigned comp) :
    scc_collect_components_csr_loop0_loop0_loop0 rev_edges live n assigned comp ridx rend_e ⦃ res =>
      SccCollectInnerInv live prevAss res.1 res.2 ∧
      countTrue assigned.val ≤ countTrue res.1.val ∧
      comp.val.length ≤ res.2.val.length ∧
      (∀ i (hi : i < comp.val.length), ∃ hres, res.2.val[i]'hres = comp.val[i]) ∧
      (∀ x, (res.2.val.drop comp.val.length).map (·.val) =
        (enqueueNeighbors (CsrGraph.toGraph ⟨#[], (rev_edges.val.map (·.val)).toArray, live.val.toArray⟩)
          (sliceList (rev_edges.val.map (·.val)).toArray ridx.val (min rend_e.val rev_edges.val.length))
          (visitedFn assigned) []).2 →
        visitedFn res.1 x =
        (enqueueNeighbors (CsrGraph.toGraph ⟨#[], (rev_edges.val.map (·.val)).toArray, live.val.toArray⟩)
          (sliceList (rev_edges.val.map (·.val)).toArray ridx.val (min rend_e.val rev_edges.val.length))
          (visitedFn assigned) []).1 x) ∧
      (∀ x, visitedFn assigned x = true → visitedFn res.1 x = true) ∧
      (∀ x ∈ res.2.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ∧
      (res.2.val.drop comp.val.length).map (·.val) =
        (enqueueNeighbors (CsrGraph.toGraph ⟨#[], (rev_edges.val.map (·.val)).toArray, live.val.toArray⟩)
          (sliceList (rev_edges.val.map (·.val)).toArray ridx.val (min rend_e.val rev_edges.val.length))
          (visitedFn assigned) []).2 ⦄ := by
  let e_csr : CsrGraph := ⟨#[], (rev_edges.val.map (·.val)).toArray, live.val.toArray⟩
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (a, c, i) =>
      SccCollectInnerInv live prevAss a c ∧
      countTrue assigned.val ≤ countTrue a.val ∧
      comp.val.length ≤ c.val.length ∧
      (∀ k (hk : k < comp.val.length), ∃ hc, c.val[k]'hc = comp.val[k]) ∧
      (∀ x, visitedFn assigned x = true → visitedFn a x = true) ∧
      (∀ x ∈ c.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ∧
      (let enq := enqueueNeighbors e_csr.toGraph
        (sliceList e_csr.edges i.val (min rend_e.val rev_edges.val.length))
        (visitedFn a) ((c.val.drop comp.val.length).map (·.val))
       let enq0 := enqueueNeighbors e_csr.toGraph
        (sliceList e_csr.edges ridx.val (min rend_e.val rev_edges.val.length))
        (visitedFn assigned) []
       enq.2 = enq0.2 ∧ (∀ x, enq.1 x = enq0.1 x))
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, i) => min rend_e.val rev_edges.val.length - i.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      SccCollectInnerInv live prevAss res.1 res.2 ∧
      countTrue assigned.val ≤ countTrue res.1.val ∧
      comp.val.length ≤ res.2.val.length ∧
      (∀ i (hi : i < comp.val.length), ∃ hres, res.2.val[i]'hres = comp.val[i]) ∧
      (∀ x, (res.2.val.drop comp.val.length).map (·.val) =
        (enqueueNeighbors e_csr.toGraph
          (sliceList e_csr.edges ridx.val (min rend_e.val rev_edges.val.length))
          (visitedFn assigned) []).2 →
        visitedFn res.1 x =
        (enqueueNeighbors e_csr.toGraph
          (sliceList e_csr.edges ridx.val (min rend_e.val rev_edges.val.length))
          (visitedFn assigned) []).1 x) ∧
      (∀ x, visitedFn assigned x = true → visitedFn res.1 x = true) ∧
      (∀ x ∈ res.2.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ∧
      (res.2.val.drop comp.val.length).map (·.val) =
        (enqueueNeighbors e_csr.toGraph
          (sliceList e_csr.edges ridx.val (min rend_e.val rev_edges.val.length))
          (visitedFn assigned) []).2)
    (fun (a, c, i) =>
      scc_collect_components_csr_loop0_loop0_loop0.body rev_edges live n rend_e a c i)
    (assigned, comp, ridx)
  apply hloop
  · rintro ⟨a, c, i⟩ ⟨hcur, hct, hlen, hpref, hmono, hdisj, henq_inv⟩
    unfold scc_collect_components_csr_loop0_loop0_loop0.body
    by_cases hi_end : i < rend_e
    · simp only [hi_end, ↓reduceIte]
      have hlen_re : (Slice.len rev_edges).val = rev_edges.val.length := rfl
      by_cases hi_re : i < Slice.len rev_edges
      · simp only [hi_re, ↓reduceIte]
        have hi_lt : i.val < rev_edges.length := by
          change i.val < rev_edges.val.length
          have : i.val < (Slice.len rev_edges).val := hi_re
          omega
        apply WP.spec_bind (Slice.index_usize_spec rev_edges i hi_lt)
        intro v hv
        have hi1_spec : i + 1#usize ⦃ i1 => i1.val = i.val + 1 ⦄ := by
          have hmax : rev_edges.val.length ≤ Usize.max := rev_edges.property
          step; omega
        have hslice_step :
            sliceList e_csr.edges i.val (min rend_e.val rev_edges.val.length) =
              v.val :: sliceList e_csr.edges (i.val + 1) (min rend_e.val rev_edges.val.length) := by
          have h1 := sliceList_succ_of_lt (xs := e_csr.edges)
            (idx := i.val) (hi := min rend_e.val rev_edges.val.length)
            (by have : i.val < rend_e.val := hi_end; have : i.val < rev_edges.val.length := hi_lt; omega)
            (by simpa [e_csr] using hi_lt)
          have hv_e : e_csr.edges[i.val]'(by simpa [e_csr] using hi_lt) = v.val := by
            simp only [e_csr, List.getElem_toArray, List.getElem_map]
            exact congrArg (fun z : Std.Usize => z.val) hv.symm
          rw [h1, hv_e]
        have hstep_if :
            (if v < n then do
              let b ← Slice.index_usize live v
              if b = true then do
                let b1 ← alloc.vec.Vec.index (core.slice.index.SliceIndexUsizeSlice Bool) a v
                if b1 = true then ok (a, c)
                else do
                  let (_, index_mut_back) ← alloc.vec.Vec.index_mut (core.slice.index.SliceIndexUsizeSlice Bool) a v
                  let comp2 ← alloc.vec.Vec.push c v
                  let assigned2 := index_mut_back true
                  ok (assigned2, comp2)
              else ok (a, c)
            else ok (a, c)) ⦃ p =>
              SccCollectInnerInv live prevAss p.1 p.2 ∧
              countTrue assigned.val ≤ countTrue p.1.val ∧
              comp.val.length ≤ p.2.val.length ∧
              (∀ k (hk : k < comp.val.length), ∃ hc, p.2.val[k]'hc = comp.val[k]) ∧
              enqueueNeighbors e_csr.toGraph [v.val] (visitedFn a) ((c.val.drop comp.val.length).map (·.val)) =
                (visitedFn p.1, (p.2.val.drop comp.val.length).map (·.val)) ∧
              (∀ x, visitedFn a x = true → visitedFn p.1 x = true) ∧
              (∀ x ∈ p.2.val, x ∈ c.val ∨ visitedFn a x.val = false) ⦄ := by
          by_cases hv_n : v < n
          · simp only [hv_n, ↓reduceIte]
            have hv_live : v.val < live.length := by
              change v.val < live.val.length
              have : v.val < n.val := hv_n
              omega
            apply WP.spec_bind (Slice.index_usize_spec live v hv_live)
            intro b hb
            have he_live_v : e_csr.toGraph.live v.val = b := by
              simp only [e_csr, CsrGraph.toGraph, CsrGraph.liveFn, List.size_toArray,
                List.getElem_toArray]
              split
              · exact hb.symm
              · have : v.val < live.val.length := hv_live; omega
            by_cases hb_t : b = true
            · simp only [hb_t, ↓reduceIte]
              have hass_len := hcur.ass_len
              have hv_a : v.val < a.length := by
                change v.val < a.val.length
                have : v.val < n.val := hv_n
                omega
              simp only [alloc.vec.Vec.index_slice_index]
              apply WP.spec_bind (alloc.vec.Vec.index_usize_spec a v hv_a)
              intro b1 hb1
              by_cases hb1_t : b1 = true
              · simp only [hb1_t, ↓reduceIte, WP.spec_ok]
                have hva_t : visitedFn a v.val = true := by
                  simp [visitedFn, show v.val < a.val.length by omega, ← hb1, hb1_t]
                refine ⟨hcur, hct, hlen, hpref, ?_, fun _ h => h, fun _ h => Or.inl h⟩
                simp [enqueueNeighbors, he_live_v, hb_t, hva_t]
              · simp only [hb1_t, Bool.false_eq_true, ↓reduceIte]
                have hb1_f : a.val[v.val] = false := by
                  have h1 : b1 = false := Bool.eq_false_iff.mpr hb1_t
                  simpa [h1] using hb1.symm
                have hva_f : visitedFn a v.val = false := by
                  simp [visitedFn, show v.val < a.val.length by omega, hb1_f]
                have hv_not_c : ∀ y ∈ c.val, y.val ≠ v.val := by
                  intro y hy heq
                  have ha := hcur.comp_ass y hy
                  have hy_lt : y.val < a.val.length := ha.1
                  have hy_t : a.val[y.val] = true := by
                    simpa [getElem!_pos a.val y.val hy_lt] using ha.2
                  have hv_t : a.val[v.val] = true := by simpa [heq] using hy_t
                  rw [hb1_f] at hv_t
                  contradiction
                have hc_max : c.val.length < Usize.max := by
                  have h1 := countTrue_le_length a.val
                  have h2 := hcur.comp_count
                  have hmax : live.val.length ≤ Usize.max := live.property
                  have h3 : countTrue (a.val.set v.val true) = countTrue a.val + 1 :=
                    countTrue_set_true_of_false a.val v.val (by omega) hb1_f
                  have h4 := countTrue_le_length (a.val.set v.val true)
                  rw [List.length_set, hcur.ass_len] at h4
                  omega
                simp only [alloc.vec.Vec.index_mut_slice_index]
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec a v hv_a)
                rintro ⟨_, a_back⟩ ⟨_, ha_back⟩
                apply WP.spec_bind (alloc.vec.Vec.push_spec c v hc_max)
                intro c2 hc2
                let a2 := a_back true
                have ha2_eq : a2 = a.set v true := congrFun ha_back true
                have hc2_eq : c2.val = c.val ++ [v] := by simpa using hc2
                change ok (a2, c2) ⦃ _ ⦄
                rw [WP.spec_ok]
                have hct2 : countTrue a2.val = countTrue a.val + 1 := by
                  rw [ha2_eq, alloc.vec.Vec.set_val_eq]
                  exact countTrue_set_true_of_false a.val v.val (by omega) hb1_f
                have hinv2 : SccCollectInnerInv live prevAss a2 c2 := by
                  refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
                  · rw [ha2_eq, alloc.vec.Vec.set_val_eq, List.length_set, hcur.ass_len]
                  · intro x hx
                    rw [hc2_eq] at hx
                    rcases List.mem_append.mp hx with h1 | h2
                    · exact hcur.comp_live x h1
                    · simp only [List.mem_singleton] at h2; subst h2
                      exact ⟨by omega, by
                        rw [getElem!_pos live.val x.val (by omega), ← hb]
                        exact hb_t⟩
                  · rw [hc2_eq]
                    exact List.nodup_append.mpr ⟨hcur.comp_nodup, List.nodup_singleton _,
                      fun x hx y hy hxy => by simp at hy; subst hy hxy; exact hv_not_c x hx rfl⟩
                  · intro x hx
                    rw [hc2_eq] at hx
                    rw [ha2_eq, alloc.vec.Vec.set_val_eq]
                    rcases List.mem_append.mp hx with h1 | h2
                    · have ha_x := hcur.comp_ass x h1
                      refine ⟨by simp [ha_x.1], ?_⟩
                      by_cases hxv : x.val = v.val
                      · simp [hxv, getElem!_pos (a.val.set v.val true) v.val (by simp; omega)]
                      · rw [getElem!_pos (a.val.set v.val true) x.val (by simp; omega),
                          List.getElem_set_ne (Ne.symm hxv)]
                        simpa [getElem!_pos a.val x.val ha_x.1] using ha_x.2
                    · simp only [List.mem_singleton] at h2; subst h2
                      refine ⟨by simp; omega, ?_⟩
                      rw [getElem!_pos (a.val.set x.val true) x.val (by simp; omega),
                        List.getElem_set_self]
                  · rw [hc2_eq, List.length_append, List.length_singleton, hct2]
                    have := hcur.comp_count; omega
                  · intro x
                    have hv_a_len : v.val < a.val.length := hv_a
                    rw [ha2_eq, visitedFn_set_eq hv_a_len]
                    by_cases hxv : x = v.val
                    · subst hxv
                      simp only [↓reduceIte, true_iff]
                      exact Or.inr ⟨v, by rw [hc2_eq]; exact List.mem_append.mpr (Or.inr List.mem_cons_self), rfl⟩
                    · simp only [hxv, ↓reduceIte, hcur.ass_iff x, hc2_eq, List.mem_append, List.mem_singleton]
                      constructor
                      · rintro (h | ⟨y, hy, rfl⟩)
                        · exact Or.inl h
                        · exact Or.inr ⟨y, Or.inl hy, rfl⟩
                      · rintro (h | ⟨y, hy | rfl, rfl⟩)
                        · exact Or.inl h
                        · exact Or.inr ⟨y, hy, rfl⟩
                        · exact absurd rfl hxv
                have hct2_ge : countTrue assigned.val ≤ countTrue a2.val := by omega
                have hc2_len_ge : comp.val.length ≤ c2.val.length := by rw [hc2_eq, List.length_append]; omega
                refine ⟨hinv2, hct2_ge, hc2_len_ge, ?_, ?_⟩
                · intro k hk
                  rcases hpref k hk with ⟨hc_k, heq_k⟩
                  refine ⟨by rw [hc2_eq, List.length_append]; omega, ?_⟩
                  rw [← heq_k]
                  simp [hc2_eq, List.getElem_append_left hc_k]
                · have hdrop : c2.val.drop comp.val.length = c.val.drop comp.val.length ++ [v] := by
                    rw [hc2_eq, List.drop_append_of_le_length hlen]
                  rw [hdrop, List.map_append, List.map_cons, List.map_nil]
                  have ha2_fn : visitedFn a2 = fun x => if x = v.val then true else visitedFn a x := by
                    funext x; rw [ha2_eq, visitedFn_set_eq (by omega)]
                  rw [ha2_fn]
                  refine ⟨by simp [enqueueNeighbors, he_live_v, hb_t, hva_f], ?_, ?_⟩
                  · intro x hx; by_cases hxv : x = v.val <;> simp [hxv, hx]
                  · intro x hx
                    rw [hc2_eq] at hx
                    rcases List.mem_append.mp hx with h1 | h2
                    · exact Or.inl h1
                    · simp only [List.mem_singleton] at h2; subst h2; exact Or.inr hva_f
            · simp only [hb_t, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
              have hbf : b = false := Bool.eq_false_iff.mpr hb_t
              refine ⟨hcur, hct, hlen, hpref, ?_, fun _ h => h, fun _ h => Or.inl h⟩
              simp [enqueueNeighbors, he_live_v, hbf]
          · simp only [hv_n, ↓reduceIte, WP.spec_ok]
            have hv_oob : ¬ v.val < live.val.length := by
              change ¬ v.val < n.val at hv_n
              omega
            have he_oob : e_csr.toGraph.live v.val = false := by
              simp [e_csr, CsrGraph.toGraph, CsrGraph.liveFn, hv_oob]
            refine ⟨hcur, hct, hlen, hpref, ?_, fun _ h => h, fun _ h => Or.inl h⟩
            simp [enqueueNeighbors, he_oob]
        apply WP.spec_bind hstep_if
        rintro ⟨a1, c1⟩ ⟨h1_inv, h1_ct, h1_len, h1_pref, h1_enq, h1_mono, h1_disj⟩
        apply WP.spec_bind hi1_spec
        intro i1 hi1_eq
        change ok (cont (a1, c1, i1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        have henq_next :
            let enq := enqueueNeighbors e_csr.toGraph
              (sliceList e_csr.edges i1.val (min rend_e.val rev_edges.val.length))
              (visitedFn a1) ((c1.val.drop comp.val.length).map (·.val))
            let enq0 := enqueueNeighbors e_csr.toGraph
              (sliceList e_csr.edges ridx.val (min rend_e.val rev_edges.val.length))
              (visitedFn assigned) []
            enq.2 = enq0.2 ∧ (∀ x, enq.1 x = enq0.1 x) := by
          dsimp only
          rw [← henq_inv.1, hi1_eq]
          have hcons : enqueueNeighbors e_csr.toGraph
              (sliceList e_csr.edges i.val (min rend_e.val rev_edges.val.length))
              (visitedFn a) ((c.val.drop comp.val.length).map (·.val)) =
              enqueueNeighbors e_csr.toGraph
                (sliceList e_csr.edges (i.val + 1) (min rend_e.val rev_edges.val.length))
                (visitedFn a1) ((c1.val.drop comp.val.length).map (·.val)) := by
            rw [hslice_step]
            simp only [enqueueNeighbors] at h1_enq ⊢
            cases hcond : (e_csr.toGraph.live v.val && !visitedFn a v.val)
            · simp only [hcond, Bool.false_eq_true, ↓reduceIte] at h1_enq ⊢
              have h1_enq1 := congrArg Prod.fst h1_enq
              have h1_enq2 := congrArg Prod.snd h1_enq
              dsimp only at h1_enq1 h1_enq2
              rw [← h1_enq1, ← h1_enq2]
            · simp only [hcond, ↓reduceIte] at h1_enq ⊢
              have h1_enq1 := congrArg Prod.fst h1_enq
              have h1_enq2 := congrArg Prod.snd h1_enq
              dsimp only at h1_enq1 h1_enq2
              rw [← h1_enq1, ← h1_enq2]
          rw [← hcons]
          exact ⟨rfl, henq_inv.2⟩
        have hmono1 : ∀ x, visitedFn assigned x = true → visitedFn a1 x = true :=
          fun x hx => h1_mono x (hmono x hx)
        have hdisj1 : ∀ x ∈ c1.val, x ∈ comp.val ∨ visitedFn assigned x.val = false := by
          intro x hx
          rcases h1_disj x hx with hx_c | hx_fa
          · exact hdisj x hx_c
          · right
            cases ha_x : visitedFn assigned x.val
            · rfl
            · exfalso; rw [hmono x ha_x] at hx_fa; contradiction
        refine ⟨⟨h1_inv, h1_ct, h1_len, h1_pref, hmono1, hdisj1, henq_next⟩, ?_⟩
        dsimp only [measure]
        have : i.val < rend_e.val := hi_end
        have : i.val < rev_edges.val.length := hi_lt
        omega
      · simp only [hi_re, ↓reduceIte, WP.spec_ok]
        have hslice_nil : sliceList e_csr.edges i.val (min rend_e.val rev_edges.val.length) = [] := by
          apply sliceList_empty_of_le
          have : ¬ i.val < (Slice.len rev_edges).val := hi_re
          omega
        rw [hslice_nil] at henq_inv
        simp only [enqueueNeighbors] at henq_inv
        exact ⟨hcur, hct, hlen, hpref, fun x _ => henq_inv.2 x, hmono, hdisj, henq_inv.1⟩
    · simp only [hi_end, ↓reduceIte, WP.spec_ok]
      have hslice_nil : sliceList e_csr.edges i.val (min rend_e.val rev_edges.val.length) = [] := by
        apply sliceList_empty_of_le
        have : ¬ i.val < rend_e.val := hi_end
        omega
      rw [hslice_nil] at henq_inv
      simp only [enqueueNeighbors] at henq_inv
      exact ⟨hcur, hct, hlen, hpref, fun x _ => henq_inv.2 x, hmono, hdisj, henq_inv.1⟩
  · exact ⟨hinv, Nat.le_refl _, Nat.le_refl _, fun k hk => ⟨hk, rfl⟩,
      fun _ h => h, fun _ h => Or.inl h, by simp⟩

private theorem scc_collect_loop1_total
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < rev_offsets.val.length) (prevAss : Nat → Bool)
    (assigned : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize) (head : Std.Usize)
    (hinv : SccCollectInnerInv live prevAss assigned comp)
    (hhead : head.val ≤ comp.val.length)
    (hne : comp.val ≠ []) :
    scc_collect_components_csr_loop0_loop0 rev_offsets rev_edges live n assigned comp head ⦃ res =>
      SccCollectInnerInv live prevAss res.1 res.2 ∧
      countTrue assigned.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ∧
      (∀ x, visitedFn assigned x = true → visitedFn res.1 x = true) ∧
      (∀ x ∈ res.2.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (a, c, h) =>
      SccCollectInnerInv live prevAss a c ∧
      countTrue assigned.val ≤ countTrue a.val ∧
      h.val ≤ c.val.length ∧
      c.val ≠ [] ∧
      (∀ x, visitedFn assigned x = true → visitedFn a x = true) ∧
      (∀ x ∈ c.val, x ∈ comp.val ∨ visitedFn assigned x.val = false)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, h) => live.val.length - h.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => SccCollectInnerInv live prevAss res.1 res.2 ∧ countTrue assigned.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ∧
      (∀ x, visitedFn assigned x = true → visitedFn res.1 x = true) ∧
      (∀ x ∈ res.2.val, x ∈ comp.val ∨ visitedFn assigned x.val = false))
    (fun (a, c, h) =>
      scc_collect_components_csr_loop0_loop0.body rev_offsets rev_edges live n a c h)
    (assigned, comp, head)
  apply hloop
  · rintro ⟨a, c, h⟩ ⟨hcur_inv, hcur_ct, hcur_h, hcur_ne, hcur_mono, hcur_disj⟩
    unfold scc_collect_components_csr_loop0_loop0.body
    have hc_le_n : c.val.length ≤ live.val.length := by
      have := hcur_inv.comp_count
      have := countTrue_le_length a.val
      rw [hcur_inv.ass_len] at this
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
      have hu_off : (c.val[h.val]).val < rev_offsets.length := by
        change (c.val[h.val]).val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets (c.val[h.val]) hu_off)
      intro ridx _
      have hu1 : c.val[h.val] + 1#usize ⦃ i1 => i1.val = (c.val[h.val]).val + 1 ⦄ := by
        have hmax : rev_offsets.val.length ≤ Usize.max := rev_offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i1 hi1_eq
      have hi1_off : i1.val < rev_offsets.length := by
        change i1.val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets i1 hi1_off)
      intro rend_e _
      have hinner := scc_collect_loop2_spec rev_edges live n hn prevAss a c ridx rend_e hcur_inv
      apply WP.spec_bind hinner
      rintro ⟨a1, c1⟩ ⟨h1_inv, h1_ct, h1_len, _, _, h1_mono, h1_disj, _⟩
      dsimp only at h1_inv h1_ct h1_len h1_mono h1_disj
      change ok (cont (a1, c1, h1)) ⦃ _ ⦄
      rw [WP.spec_ok]
      have h1_ne : c1.val ≠ [] := by
        intro hnil
        rw [hnil] at h1_len
        simp only [List.length_nil] at h1_len
        have : c.val.length = 0 := by omega
        exact hcur_ne (List.eq_nil_of_length_eq_zero this)
      have hh_lt_val : h.val < c.val.length := by simpa using hh_lt_c
      have hh_lt_live : h.val < live.val.length := by omega
      have hmono1 : ∀ x, visitedFn assigned x = true → visitedFn a1 x = true :=
        fun x hx => h1_mono x (hcur_mono x hx)
      have hdisj1 : ∀ x ∈ c1.val, x ∈ comp.val ∨ visitedFn assigned x.val = false := by
        intro x hx
        rcases h1_disj x hx with hx_c | hx_fa
        · exact hcur_disj x hx_c
        · right
          cases ha_x : visitedFn assigned x.val
          · rfl
          · exfalso; rw [hcur_mono x ha_x] at hx_fa; contradiction
      refine ⟨⟨h1_inv, Nat.le_trans hcur_ct h1_ct, by omega, h1_ne, hmono1, hdisj1⟩, ?_⟩
      dsimp only [measure]
      omega
    · simp only [hh_lt, ↓reduceIte, WP.spec_ok]
      exact ⟨hcur_inv, hcur_ct, hcur_ne, hcur_mono, hcur_disj⟩
  · exact ⟨hinv, Nat.le_refl _, hhead, hne, fun _ h => h, fun _ h => Or.inl h⟩

private theorem scc_collect_loop1_refines
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < rev_offsets.val.length)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) (prevAss : Nat → Bool)
    (assigned : alloc.vec.Vec Bool) (comp : alloc.vec.Vec Std.Usize) (head : Std.Usize)
    (hinv : SccCollectInnerInv live prevAss assigned comp)
    (hhead : head.val ≤ comp.val.length)
    (hne : comp.val ≠ []) :
    scc_collect_components_csr_loop0_loop0 rev_offsets rev_edges live n assigned comp head ⦃ res =>
      SccCollectInnerInv live prevAss res.1 res.2 ∧
      countTrue assigned.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ∧
      (∀ x, visitedFn assigned x = true → visitedFn res.1 x = true) ∧
      (∀ x ∈ res.2.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ∧
      res.2.val.map (·.val) =
        bfsLoop (slicesToCsr rev_offsets rev_edges live).toGraph (live.val.length - head.val)
          (visitedFn assigned) ((comp.val.drop head.val).map (·.val))
          ((comp.val.take head.val).map (·.val)) ⦄ := by
  let cRev := slicesToCsr rev_offsets rev_edges live
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (a, c, h) =>
      SccCollectInnerInv live prevAss a c ∧
      countTrue assigned.val ≤ countTrue a.val ∧
      h.val ≤ c.val.length ∧
      c.val ≠ [] ∧
      (∀ x, visitedFn assigned x = true → visitedFn a x = true) ∧
      (∀ x ∈ c.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ∧
      bfsLoop cRev.toGraph (live.val.length - h.val) (visitedFn a)
        ((c.val.drop h.val).map (·.val)) ((c.val.take h.val).map (·.val)) =
      bfsLoop cRev.toGraph (live.val.length - head.val) (visitedFn assigned)
        ((comp.val.drop head.val).map (·.val)) ((comp.val.take head.val).map (·.val))
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (_, _, h) => live.val.length - h.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      SccCollectInnerInv live prevAss res.1 res.2 ∧
      countTrue assigned.val ≤ countTrue res.1.val ∧
      res.2.val ≠ [] ∧
      (∀ x, visitedFn assigned x = true → visitedFn res.1 x = true) ∧
      (∀ x ∈ res.2.val, x ∈ comp.val ∨ visitedFn assigned x.val = false) ∧
      res.2.val.map (·.val) =
        bfsLoop cRev.toGraph (live.val.length - head.val) (visitedFn assigned)
          ((comp.val.drop head.val).map (·.val)) ((comp.val.take head.val).map (·.val)))
    (fun (a, c, h) =>
      scc_collect_components_csr_loop0_loop0.body rev_offsets rev_edges live n a c h)
    (assigned, comp, head)
  apply hloop
  · rintro ⟨a, c, h⟩ ⟨hcur_inv, hcur_ct, hcur_h, hcur_ne, hcur_mono, hcur_disj, hcur_bfs⟩
    unfold scc_collect_components_csr_loop0_loop0.body
    have hc_le_n : c.val.length ≤ live.val.length := by
      have := hcur_inv.comp_count
      have := countTrue_le_length a.val
      rw [hcur_inv.ass_len] at this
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
      have hu_off : (c.val[h.val]).val < rev_offsets.length := by
        change (c.val[h.val]).val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets (c.val[h.val]) hu_off)
      intro ridx hridx
      have hu1 : c.val[h.val] + 1#usize ⦃ i1 => i1.val = (c.val[h.val]).val + 1 ⦄ := by
        have hmax : rev_offsets.val.length ≤ Usize.max := rev_offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i1 hi1_eq
      have hi1_off : i1.val < rev_offsets.length := by
        change i1.val < rev_offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec rev_offsets i1 hi1_off)
      intro rend_e hrend_e
      have hinner := scc_collect_loop2_spec rev_edges live n hn prevAss a c ridx rend_e hcur_inv
      apply WP.spec_bind hinner
      rintro ⟨a1, c1⟩ ⟨h1_inv, h1_ct, h1_len, h1_pref, h1_vis, h1_mono, h1_disj, h1_drop⟩
      dsimp only at h1_inv h1_ct h1_len h1_pref h1_vis h1_mono h1_disj h1_drop
      change ok (cont (a1, c1, h1)) ⦃ _ ⦄
      rw [WP.spec_ok]
      have h1_ne : c1.val ≠ [] := by
        intro hnil
        rw [hnil] at h1_len
        simp only [List.length_nil] at h1_len
        have : c.val.length = 0 := by omega
        exact hcur_ne (List.eq_nil_of_length_eq_zero this)
      have hh_lt_val : h.val < c.val.length := by simpa using hh_lt_c
      have hh_lt_live : h.val < live.val.length := by omega
      have hbfs_next :
          bfsLoop cRev.toGraph (live.val.length - h1.val) (visitedFn a1)
            ((c1.val.drop h1.val).map (·.val)) ((c1.val.take h1.val).map (·.val)) =
          bfsLoop cRev.toGraph (live.val.length - head.val) (visitedFn assigned)
            ((comp.val.drop head.val).map (·.val)) ((comp.val.take head.val).map (·.val)) := by
        rw [← hcur_bfs]
        have hdiff : live.val.length - h.val = (live.val.length - h1.val) + 1 := by omega
        have hdrop_c : c.val.drop h.val = c.val[h.val] :: c.val.drop (h.val + 1) :=
          List.drop_eq_getElem_cons hh_lt_val
        have htake_c : c1.val.take h1.val = c.val.take h.val ++ [c.val[h.val]] := by
          rw [hh1_eq, List.take_succ_eq_append_getElem (by omega)]
          have htake_eq : c1.val.take h.val = c.val.take h.val := by
            apply List.ext_getElem (by simp; omega)
            intro k hk1 hk2
            simp only [List.length_take] at hk2
            have hk_c : k < c.val.length := by omega
            rcases h1_pref k hk_c with ⟨hc1_k, heq_k⟩
            simpa [List.getElem_take] using heq_k
          have hlast_eq : c1.val[h.val]'(by omega) = c.val[h.val] := by
            rcases h1_pref h.val hh_lt_val with ⟨hc1_h, heq_h⟩
            exact heq_h
          rw [htake_eq, hlast_eq]
        have hdrop_c1 : c1.val.drop h1.val =
            c.val.drop (h.val + 1) ++ c1.val.drop c.val.length := by
          have h1 : c1.val.drop h1.val =
              (c1.val.take c.val.length).drop h1.val ++ c1.val.drop c.val.length := by
            have := List.take_append_drop c.val.length c1.val
            calc c1.val.drop h1.val
                = (c1.val.take c.val.length ++ c1.val.drop c.val.length).drop h1.val := by
                    rw [List.take_append_drop]
              _ = (c1.val.take c.val.length).drop h1.val ++ c1.val.drop c.val.length := by
                    rw [List.drop_append_of_le_length (by simp; omega)]
          have htake_full : c1.val.take c.val.length = c.val := by
            apply List.ext_getElem (by simp; omega)
            intro k hk1 hk2
            rcases h1_pref k hk2 with ⟨hc1_k, heq_k⟩
            simpa [List.getElem_take] using heq_k
          rw [h1, htake_full, hh1_eq]
        have hc_off_sz := hcRev.1
        have hc_off_bnd := hcRev.2.2.1
        have hu_lt_off : (c.val[h.val]).val + 1 < rev_offsets.val.length := by omega
        have hrend_val : rend_e.val = cRev.offsets[(c.val[h.val]).val + 1]! := by
          simp only [cRev, slicesToCsr]
          rw [getElem!_pos _ _ (by simp; omega)]
          simp only [List.getElem_toArray, List.getElem_map, ← hi1_eq]
          exact congrArg (fun z : Std.Usize => z.val) hrend_e
        have hridx_val : ridx.val = cRev.offsets[(c.val[h.val]).val]! := by
          simp only [cRev, slicesToCsr]
          rw [getElem!_pos _ _ (by simp; omega)]
          simp only [List.getElem_toArray, List.getElem_map]
          exact congrArg (fun z : Std.Usize => z.val) hridx
        have hrend_le : rend_e.val ≤ rev_edges.val.length := by
          have hb := hc_off_bnd i1.val (by simpa [cRev, slicesToCsr] using hi1_off)
          simp only [slicesToCsr, List.size_toArray, List.length_map] at hb
          have hi1_lt_ro : i1.val < (rev_offsets.val.map (·.val)).toArray.size := by
            rw [List.size_toArray, List.length_map]; omega
          rw [getElem!_pos (rev_offsets.val.map (·.val)).toArray i1.val hi1_lt_ro] at hb
          simp only [List.getElem_toArray, List.getElem_map] at hb
          have h2 : rend_e.val = (rev_offsets.val[i1.val]'(by omega)).val :=
            congrArg (fun z : Std.Usize => z.val) hrend_e
          omega
        have hnbr_eq : sliceList (rev_edges.val.map (·.val)).toArray ridx.val
            (min rend_e.val rev_edges.val.length) = cRev.toGraph.neighbors (c.val[h.val]).val := by
          rw [Nat.min_eq_left hrend_le, hridx_val, hrend_val]
          simp only [cRev, CsrGraph.toGraph, CsrGraph.neighborsFn, slicesToCsr,
            List.size_toArray, List.length_map]
          split
          · rw [getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; omega),
              getElem!_pos _ _ (by rw [List.size_toArray, List.length_map]; omega)]
          · omega
        have hgraph_eq :
            (CsrGraph.toGraph ⟨#[], (rev_edges.val.map (·.val)).toArray, live.val.toArray⟩).live =
            cRev.toGraph.live := rfl
        have henq_vis_eq : visitedFn a1 =
            (enqueueNeighbors cRev.toGraph (cRev.toGraph.neighbors (c.val[h.val]).val)
              (visitedFn a) []).1 := by
          funext x
          have hvis_x := h1_vis x h1_drop
          rw [hnbr_eq] at hvis_x
          have h_enq_live : ∀ (g1 g2 : Graph), g1.live = g2.live →
              ∀ nbrs vis acc, enqueueNeighbors g1 nbrs vis acc = enqueueNeighbors g2 nbrs vis acc := by
            intro g1 g2 hgl nbrs vis acc
            induction nbrs generalizing vis acc with
            | nil => simp [enqueueNeighbors]
            | cons w ws ihw =>
                simp only [enqueueNeighbors, hgl]
                split <;> exact ihw _ _
          rw [h_enq_live _ cRev.toGraph hgraph_eq] at hvis_x
          exact hvis_x
        have henq_added_eq : (c1.val.drop c.val.length).map (·.val) =
            (enqueueNeighbors cRev.toGraph (cRev.toGraph.neighbors (c.val[h.val]).val)
              (visitedFn a) []).2 := by
          rw [hnbr_eq] at h1_drop
          have h_enq_live : ∀ (g1 g2 : Graph), g1.live = g2.live →
              ∀ nbrs vis acc, enqueueNeighbors g1 nbrs vis acc = enqueueNeighbors g2 nbrs vis acc := by
            intro g1 g2 hgl nbrs vis acc
            induction nbrs generalizing vis acc with
            | nil => simp [enqueueNeighbors]
            | cons w ws ihw =>
                simp only [enqueueNeighbors, hgl]
                split <;> exact ihw _ _
          rw [h_enq_live _ cRev.toGraph hgraph_eq] at h1_drop
          exact h1_drop
        rw [hdiff, hdrop_c, List.map_cons, bfsLoop]
        dsimp only
        rw [henq_vis_eq, hdrop_c1, List.map_append, henq_added_eq, htake_c, List.map_append,
          List.map_cons, List.map_nil]
      have hmono1 : ∀ x, visitedFn assigned x = true → visitedFn a1 x = true :=
        fun x hx => h1_mono x (hcur_mono x hx)
      have hdisj1 : ∀ x ∈ c1.val, x ∈ comp.val ∨ visitedFn assigned x.val = false := by
        intro x hx
        rcases h1_disj x hx with hx_c | hx_fa
        · exact hcur_disj x hx_c
        · right
          cases ha_x : visitedFn assigned x.val
          · rfl
          · exfalso; rw [hcur_mono x ha_x] at hx_fa; contradiction
      refine ⟨⟨h1_inv, Nat.le_trans hcur_ct h1_ct, by omega, h1_ne, hmono1, hdisj1, hbfs_next⟩, ?_⟩
      dsimp only [measure]
      omega
    · simp only [hh_lt, ↓reduceIte, WP.spec_ok]
      have hh_eq_len : h.val = c.val.length := by
        have : ¬ h.val < (alloc.vec.Vec.len c).val := hh_lt
        omega
      have hdrop_nil : (c.val.drop h.val).map (·.val) = [] := by
        simp [hh_eq_len]
      have htake_all : c.val.take h.val = c.val := by
        simp [hh_eq_len]
      rw [hdrop_nil, htake_all] at hcur_bfs
      have hbfs_done :
          bfsLoop cRev.toGraph (live.val.length - h.val) (visitedFn a) [] (c.val.map (·.val)) =
          c.val.map (·.val) := by
        cases hfuel : live.val.length - h.val <;> simp [bfsLoop]
      rw [hbfs_done] at hcur_bfs
      exact ⟨hcur_inv, hcur_ct, hcur_ne, hcur_mono, hcur_disj, hcur_bfs⟩
  · exact ⟨hinv, Nat.le_refl _, hhead, hne, fun _ h => h, fun _ h => Or.inl h, rfl⟩

private theorem scc_collect_outer_total
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (finish_order : alloc.vec.Vec Std.Usize) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < rev_offsets.val.length)
    (assigned : alloc.vec.Vec Bool)
    (components : alloc.vec.Vec (alloc.vec.Vec Std.Usize))
    (pos : Std.Usize)
    (hpos : pos.val ≤ finish_order.val.length)
    (hass_len : assigned.val.length = live.val.length)
    (hcomp_ne : ∀ c ∈ components.val, c.val ≠ [])
    (hcomp_live : ∀ c ∈ components.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true)
    (hcomp_nodup : ∀ c ∈ components.val, c.val.Nodup)
    (hcomp_disj : components.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val))
    (hcomp_ass : ∀ c ∈ components.val, ∀ x ∈ c.val, x.val < assigned.val.length ∧ assigned.val[x.val]! = true)
    (hcomp_ct : components.val.length ≤ countTrue assigned.val) :
    scc_collect_components_csr_loop0 rev_offsets rev_edges live finish_order n assigned components pos ⦃ res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Prop :=
    fun (a, comps, p) =>
      p.val ≤ finish_order.val.length ∧
      a.val.length = live.val.length ∧
      (∀ c ∈ comps.val, c.val ≠ []) ∧
      (∀ c ∈ comps.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ comps.val, c.val.Nodup) ∧
      comps.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ∧
      (∀ c ∈ comps.val, ∀ x ∈ c.val, x.val < a.val.length ∧ a.val[x.val]! = true) ∧
      comps.val.length ≤ countTrue a.val
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Nat :=
    fun (_, _, p) => p.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val))
    (fun (a, comps, p) =>
      scc_collect_components_csr_loop0.body rev_offsets rev_edges live finish_order n a comps p)
    (assigned, components, pos)
  apply hloop
  · rintro ⟨a, comps, p⟩ ⟨hp_le, ha_len, hc_ne, hc_live, hc_nd, hc_disj, hc_ass, hc_ct⟩
    unfold scc_collect_components_csr_loop0.body
    by_cases hp_pos : p > 0#usize
    · simp only [hp_pos, ↓reduceIte]
      have hp_val_pos : 0 < p.val := hp_pos
      have hp1_spec : p - 1#usize ⦃ p1 => p1.val = p.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind hp1_spec
      intro p1 hp1_eq
      have hp1_fo : p1.val < finish_order.length := by
        change p1.val < finish_order.val.length; omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec finish_order p1 hp1_fo)
      intro root _
      have hskip_post : inv (a, comps, p1) ∧ measure (a, comps, p1) < measure (a, comps, p) := by
        refine ⟨⟨by omega, ha_len, hc_ne, hc_live, hc_nd, hc_disj, hc_ass, hc_ct⟩, ?_⟩
        dsimp only [measure]; omega
      by_cases hroot_n : root < n
      · simp only [hroot_n, ↓reduceIte]
        have hroot_live : root.val < live.length := by
          change root.val < live.val.length
          have : root.val < n.val := hroot_n
          omega
        apply WP.spec_bind (Slice.index_usize_spec live root hroot_live)
        intro b_live hb_live
        by_cases hb_true : b_live = true
        · simp only [hb_true, ↓reduceIte]
          have hroot_a : root.val < a.length := by
            change root.val < a.val.length
            have : root.val < n.val := hroot_n
            omega
          apply WP.spec_bind (alloc.vec.Vec.index_usize_spec a root hroot_a)
          intro b_ass hb_ass
          by_cases hb_ass_true : b_ass = true
          · simp only [hb_ass_true, ↓reduceIte]
            change ok (cont (a, comps, p1)) ⦃ _ ⦄
            rw [WP.spec_ok]
            exact hskip_post
          · simp only [hb_ass_true, Bool.false_eq_true, ↓reduceIte]
            have ha_root_f : a.val[root.val] = false := by
              have h1 : b_ass = false := Bool.eq_false_iff.mpr hb_ass_true
              simpa [h1] using hb_ass.symm
            simp only [alloc.vec.Vec.index_mut_slice_index]
            apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec a root hroot_a)
            rintro ⟨_, a_back⟩ ⟨_, ha_back⟩
            have hnew_push : alloc.vec.Vec.push (alloc.vec.Vec.new Std.Usize) root ⦃ c0 =>
                c0.val = [root] ⦄ := by
              have h0_lt_max : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
                have h0_len : (alloc.vec.Vec.new Std.Usize).val.length = 0 := rfl
                change 0 < Usize.max
                scalar_tac
              apply WP.spec_mono (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) root h0_lt_max)
              intro c0 hc0
              simpa [alloc.vec.Vec.new] using hc0
            apply WP.spec_bind hnew_push
            intro comp0 hcomp0_eq
            let a1 := a_back true
            have ha1_eq : a1 = a.set root true := congrFun ha_back true
            have hct1 : countTrue a1.val = countTrue a.val + 1 := by
              rw [ha1_eq, alloc.vec.Vec.set_val_eq]
              exact countTrue_set_true_of_false a.val root.val (by omega) ha_root_f
            have hinner_inv : SccCollectInnerInv live (visitedFn a) a1 comp0 := by
              refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
              · rw [ha1_eq, alloc.vec.Vec.set_val_eq, List.length_set, ha_len]
              · intro x hx
                rw [hcomp0_eq, List.mem_singleton] at hx; subst x
                rw [getElem!_pos live.val root.val (by omega)]
                exact ⟨by omega, by simpa using hb_true ▸ hb_live.symm⟩
              · rw [hcomp0_eq]; exact List.nodup_singleton _
              · intro x hx
                rw [hcomp0_eq, List.mem_singleton] at hx; subst x
                rw [ha1_eq, alloc.vec.Vec.set_val_eq]
                refine ⟨by simp; omega, ?_⟩
                rw [getElem!_pos (a.val.set root.val true) root.val (by simp; omega),
                  List.getElem_set_self]
              · rw [hcomp0_eq, List.length_singleton, hct1]; omega
              · intro x
                rw [ha1_eq, visitedFn_set_eq (by omega), hcomp0_eq]
                by_cases hxr : x = root.val
                · subst hxr; simp
                · simp only [hxr, ↓reduceIte, List.mem_singleton]
                  exact ⟨fun h => Or.inl h,
                    fun h => h.elim id (fun ⟨y, hy, heq⟩ => absurd (hy ▸ heq).symm hxr)⟩
            apply WP.spec_bind
              (scc_collect_loop1_total rev_offsets rev_edges live n hn hoff (visitedFn a) a1 comp0 0#usize hinner_inv
                (by simp [hcomp0_eq]) (by simp [hcomp0_eq]))
            rintro ⟨a2, comp1⟩ ⟨h2_inv, h2_ct, h2_ne, h2_mono, h2_disj⟩
            dsimp only at h2_inv h2_ct h2_ne h2_mono h2_disj
            have hcomps_max : comps.val.length < Usize.max := by
              have hmax : live.val.length ≤ Usize.max := live.property
              have hct2_le := countTrue_le_length a2.val
              rw [h2_inv.ass_len] at hct2_le
              omega
            apply WP.spec_bind (alloc.vec.Vec.push_spec comps comp1 hcomps_max)
            intro comps1 hcomps1_eq
            change ok (cont (a2, comps1, p1)) ⦃ _ ⦄
            rw [WP.spec_ok]
            have hcomps1_val : comps1.val = comps.val ++ [comp1] := by simpa using hcomps1_eq
            have hc_ass_a2 : ∀ c ∈ comps.val, ∀ x ∈ c.val,
                x.val < a2.val.length ∧ a2.val[x.val]! = true := by
              intro c hc x hx
              have hxa := hc_ass c hc x hx
              have hxt : visitedFn a1 x.val = true := by
                have hxa1 : visitedFn a x.val = true := by
                  simp only [visitedFn, hxa.1, ↓reduceDIte]
                  simpa [getElem!_pos a.val x.val hxa.1] using hxa.2
                rw [ha1_eq, visitedFn_set_eq (by omega)]
                split
                · rfl
                · exact hxa1
              have hxt2 := h2_mono x.val hxt
              simp only [visitedFn] at hxt2
              split at hxt2
              · rename_i hx2; refine ⟨hx2, by simpa [getElem!_pos a2.val x.val hx2] using hxt2⟩
              · contradiction
            have hcomp1_disj : ∀ c ∈ comps.val, ∀ x, x ∈ c.val → x ∉ comp1.val := by
              intro c hc x hxc hx_comp1
              have hxa := hc_ass c hc x hxc
              have hxt : visitedFn a x.val = true := by
                simp only [visitedFn, hxa.1, ↓reduceDIte]
                simpa [getElem!_pos a.val x.val hxa.1] using hxa.2
              rcases h2_disj x hx_comp1 with hx_c0 | hx_fa1
              · rw [hcomp0_eq, List.mem_singleton] at hx_c0
                subst hx_c0
                have : a.val[x.val] = true := by simpa [getElem!_pos a.val x.val hxa.1] using hxa.2
                rw [ha_root_f] at this
                contradiction
              · have hxt1 : visitedFn a1 x.val = true := by
                  rw [ha1_eq, visitedFn_set_eq (by omega)]
                  split
                  · rfl
                  · exact hxt
                rw [hxt1] at hx_fa1
                contradiction
            refine ⟨⟨by omega, h2_inv.ass_len, ?_, ?_, ?_, ?_, ?_, ?_⟩, ?_⟩
            · intro c hc
              rw [hcomps1_val] at hc
              rcases List.mem_append.mp hc with h1 | h2
              · exact hc_ne c h1
              · simp only [List.mem_singleton] at h2; subst h2; exact h2_ne
            · intro c hc x hx
              rw [hcomps1_val] at hc
              rcases List.mem_append.mp hc with h1 | h2
              · exact hc_live c h1 x hx
              · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_live x hx
            · intro c hc
              rw [hcomps1_val] at hc
              rcases List.mem_append.mp hc with h1 | h2
              · exact hc_nd c h1
              · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_nodup
            · rw [hcomps1_val]
              refine List.pairwise_append.mpr ⟨hc_disj, List.pairwise_singleton _ _, ?_⟩
              intro c hc c' hc'
              simp only [List.mem_singleton] at hc'; subst hc'
              exact hcomp1_disj c hc
            · intro c hc x hx
              rw [hcomps1_val] at hc
              rcases List.mem_append.mp hc with h1 | h2
              · exact hc_ass_a2 c h1 x hx
              · simp only [List.mem_singleton] at h2; subst h2; exact h2_inv.comp_ass x hx
            · rw [hcomps1_val, List.length_append, List.length_singleton]
              omega
            · dsimp only [measure]; omega
        · simp only [hb_true, Bool.false_eq_true, ↓reduceIte]
          change ok (cont (a, comps, p1)) ⦃ _ ⦄
          rw [WP.spec_ok]
          exact hskip_post
      · simp only [hroot_n, ↓reduceIte]
        change ok (cont (a, comps, p1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        exact hskip_post
    · simp only [hp_pos, ↓reduceIte, WP.spec_ok]
      exact ⟨hc_ne, hc_live, hc_nd, hc_disj⟩
  · exact ⟨hpos, hass_len, hcomp_ne, hcomp_live, hcomp_nodup, hcomp_disj, hcomp_ass, hcomp_ct⟩

private theorem scc_collect_outer_refines
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (finish_order : alloc.vec.Vec Std.Usize) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < rev_offsets.val.length)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (assigned : alloc.vec.Vec Bool)
    (components : alloc.vec.Vec (alloc.vec.Vec Std.Usize))
    (pos : Std.Usize)
    (hpos : pos.val ≤ finish_order.val.length)
    (hass_len : assigned.val.length = live.val.length)
    (hcomp_ct : components.val.length ≤ countTrue assigned.val)
    (hass_closed : ∀ u v, (slicesToCsr rev_offsets rev_edges live).toGraph.Edge u v →
      visitedFn assigned u = true → visitedFn assigned v = true) :
    scc_collect_components_csr_loop0 rev_offsets rev_edges live finish_order n assigned components pos ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        sccCollectAux (slicesToCsr rev_offsets rev_edges live).toGraph
          ((finish_order.val.map (·.val)).take pos.val).reverse
          (visitedFn assigned) (components.val.map (fun c => c.val.map (·.val))) ⦄ := by
  let cRev := slicesToCsr rev_offsets rev_edges live
  have hwfRev : cRev.toGraph.WellFormed := CsrGraph.toGraph_wellFormed hcRev
  let target :=
    sccCollectAux cRev.toGraph ((finish_order.val.map (·.val)).take pos.val).reverse
      (visitedFn assigned) (components.val.map (fun c => c.val.map (·.val)))
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Prop :=
    fun (a, comps, p) =>
      p.val ≤ finish_order.val.length ∧
      a.val.length = live.val.length ∧
      comps.val.length ≤ countTrue a.val ∧
      (∀ u v, cRev.toGraph.Edge u v → visitedFn a u = true → visitedFn a v = true) ∧
      sccCollectAux cRev.toGraph ((finish_order.val.map (·.val)).take p.val).reverse
        (visitedFn a) (comps.val.map (fun c => c.val.map (·.val))) = target
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec (alloc.vec.Vec Std.Usize) × Std.Usize) → Nat :=
    fun (_, _, p) => p.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.map (fun c => c.val.map (·.val)) = target)
    (fun (a, comps, p) =>
      scc_collect_components_csr_loop0.body rev_offsets rev_edges live finish_order n a comps p)
    (assigned, components, pos)
  apply hloop
  · rintro ⟨a, comps, p⟩ ⟨hp_le, ha_len, hc_ct, ha_closed, hcur_t⟩
    unfold scc_collect_components_csr_loop0.body
    by_cases hp_pos : p > 0#usize
    · simp only [hp_pos, ↓reduceIte]
      have hp_val_pos : 0 < p.val := hp_pos
      have hp1_spec : p - 1#usize ⦃ p1 => p1.val = p.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind hp1_spec
      intro p1 hp1_eq
      have hp1_fo : p1.val < finish_order.length := by
        change p1.val < finish_order.val.length; omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec finish_order p1 hp1_fo)
      intro root hroot
      have htake_rev : ((finish_order.val.map (·.val)).take p.val).reverse =
          root.val :: ((finish_order.val.map (·.val)).take p1.val).reverse := by
        have hp_eq : p.val = p1.val + 1 := by omega
        rw [hp_eq, List.take_succ_eq_append_getElem (by simp; omega), List.reverse_append,
          List.reverse_cons, List.reverse_nil, List.nil_append, List.singleton_append]
        simp [hroot]
      have hskip_post : (cRev.toGraph.live root.val && !visitedFn a root.val) = false →
          inv (a, comps, p1) ∧ measure (a, comps, p1) < measure (a, comps, p) := by
        intro hcond_f
        have hnext_t :
            sccCollectAux cRev.toGraph ((finish_order.val.map (·.val)).take p1.val).reverse
              (visitedFn a) (comps.val.map (fun c => c.val.map (·.val))) = target := by
          rw [← hcur_t, htake_rev]
          simp [sccCollectAux, hcond_f]
        refine ⟨⟨by omega, ha_len, hc_ct, ha_closed, hnext_t⟩, ?_⟩
        dsimp only [measure]; omega
      by_cases hroot_n : root < n
      · simp only [hroot_n, ↓reduceIte]
        have hroot_live : root.val < live.length := by
          change root.val < live.val.length
          have : root.val < n.val := hroot_n
          omega
        apply WP.spec_bind (Slice.index_usize_spec live root hroot_live)
        intro b_live hb_live
        have hc_live_root : cRev.toGraph.live root.val = b_live := by
          simp only [cRev, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, List.size_toArray,
            List.getElem_toArray]
          split
          · exact hb_live.symm
          · have : root.val < live.val.length := hroot_live; omega
        by_cases hb_true : b_live = true
        · simp only [hb_true, ↓reduceIte]
          have hroot_a : root.val < a.length := by
            change root.val < a.val.length
            have : root.val < n.val := hroot_n
            omega
          apply WP.spec_bind (alloc.vec.Vec.index_usize_spec a root hroot_a)
          intro b_ass hb_ass
          by_cases hb_ass_true : b_ass = true
          · simp only [hb_ass_true, ↓reduceIte]
            change ok (cont (a, comps, p1)) ⦃ _ ⦄
            rw [WP.spec_ok]
            have hroot_vis_t : visitedFn a root.val = true := by
              dsimp [visitedFn]; split_ifs with h; rw [← hb_ass, hb_ass_true]; exact absurd hroot_a h
            exact hskip_post (by simp [hc_live_root, hb_true, hroot_vis_t])
          · simp only [hb_ass_true, Bool.false_eq_true, ↓reduceIte]
            have ha_root_f : a.val[root.val] = false := by
              have h1 : b_ass = false := Bool.eq_false_iff.mpr hb_ass_true
              simpa [h1] using hb_ass.symm
            have hroot_not_ass : visitedFn a root.val = false := by
              dsimp [visitedFn]; split_ifs with h; exact ha_root_f; exact absurd hroot_a h
            simp only [alloc.vec.Vec.index_mut_slice_index]
            apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec a root hroot_a)
            rintro ⟨_, a_back⟩ ⟨_, ha_back⟩
            have hnew_push : alloc.vec.Vec.push (alloc.vec.Vec.new Std.Usize) root ⦃ c0 =>
                c0.val = [root] ⦄ := by
              have h0_lt_max : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
                have h0_len : (alloc.vec.Vec.new Std.Usize).val.length = 0 := rfl
                change 0 < Usize.max
                scalar_tac
              apply WP.spec_mono (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) root h0_lt_max)
              intro c0 hc0
              simpa [alloc.vec.Vec.new] using hc0
            apply WP.spec_bind hnew_push
            intro comp0 hcomp0_eq
            let a1 := a_back true
            have ha1_eq : a1 = a.set root true := congrFun ha_back true
            have hct1 : countTrue a1.val = countTrue a.val + 1 := by
              rw [ha1_eq, alloc.vec.Vec.set_val_eq]
              exact countTrue_set_true_of_false a.val root.val (by omega) ha_root_f
            have hinner_inv : SccCollectInnerInv live (visitedFn a) a1 comp0 := by
              refine ⟨?_, ?_, ?_, ?_, ?_, ?_⟩
              · rw [ha1_eq, alloc.vec.Vec.set_val_eq, List.length_set, ha_len]
              · intro x hx
                rw [hcomp0_eq, List.mem_singleton] at hx; subst x
                rw [getElem!_pos live.val root.val (by omega)]
                exact ⟨by omega, by simpa using hb_true ▸ hb_live.symm⟩
              · rw [hcomp0_eq]; exact List.nodup_singleton _
              · intro x hx
                rw [hcomp0_eq, List.mem_singleton] at hx; subst x
                rw [ha1_eq, alloc.vec.Vec.set_val_eq]
                refine ⟨by simp; omega, ?_⟩
                rw [getElem!_pos (a.val.set root.val true) root.val (by simp; omega),
                  List.getElem_set_self]
              · rw [hcomp0_eq, List.length_singleton, hct1]; omega
              · intro x
                rw [ha1_eq, visitedFn_set_eq (by omega), hcomp0_eq]
                by_cases hxr : x = root.val
                · subst hxr; simp
                · simp only [hxr, ↓reduceIte, List.mem_singleton]
                  exact ⟨fun h => Or.inl h,
                    fun h => h.elim id (fun ⟨y, hy, heq⟩ => absurd (hy ▸ heq).symm hxr)⟩
            apply WP.spec_bind
              (scc_collect_loop1_refines rev_offsets rev_edges live n hn hoff hcRev (visitedFn a) a1 comp0 0#usize
                hinner_inv (by simp [hcomp0_eq]) (by simp [hcomp0_eq]))
            rintro ⟨a2, comp1⟩ ⟨h2_inv, h2_ct, h2_ne, h2_mono, h2_disj, h2_bfs⟩
            dsimp only at h2_inv h2_ct h2_ne h2_mono h2_disj h2_bfs
            have hcomps_max : comps.val.length < Usize.max := by
              have hmax : live.val.length ≤ Usize.max := live.property
              have hct2_le := countTrue_le_length a2.val
              rw [h2_inv.ass_len] at hct2_le
              omega
            apply WP.spec_bind (alloc.vec.Vec.push_spec comps comp1 hcomps_max)
            intro comps1 hcomps1_eq
            change ok (cont (a2, comps1, p1)) ⦃ _ ⦄
            rw [WP.spec_ok]
            have hcomps1_val : comps1.val = comps.val ++ [comp1] := by simpa using hcomps1_eq
            have hroot_live_t : cRev.toGraph.live root.val = true := by rw [hc_live_root, hb_true]
            have ha1_fn : visitedFn a1 = fun x => if x = root.val then true else visitedFn a x := by
              funext x; rw [ha1_eq, visitedFn_set_eq (by omega)]
            have hbfs_irrel :
                bfsLoop cRev.toGraph (live.val.length - (0#usize).val) (visitedFn a1)
                  ((comp0.val.drop (0#usize).val).map (·.val))
                  ((comp0.val.take (0#usize).val).map (·.val)) =
                bfsLoop cRev.toGraph cRev.toGraph.nodeBound
                  (fun x => if x = root.val then true else visitedFn a x) [root.val] [] := by
              simp only [show (0#usize).val = 0 by rfl, Nat.sub_zero, List.drop_zero, List.take_zero,
                List.map_nil, hcomp0_eq, List.map_cons, ha1_fn]
              apply bfsLoop_avoiding_fuel_irrel hwfRev (visitedFn a) ha_closed
              · exact bfsAvoidInv_init (visitedFn a) ha_closed hroot_live_t hroot_not_ass
              · simp [cRev, CsrGraph.toGraph, slicesToCsr]
              · simp [cRev, CsrGraph.toGraph, slicesToCsr]
            have hcomp1_eq : comp1.val.map (·.val) =
                bfsLoop cRev.toGraph cRev.toGraph.nodeBound
                  (fun x => if x = root.val then true else visitedFn a x) [root.val] [] := by
              rw [h2_bfs, hbfs_irrel]
            have hbfs_avoid := bfsLoop_avoiding_spec hwfRev (visitedFn a) ha_closed
              cRev.toGraph.nodeBound (fun x => if x = root.val then true else visitedFn a x) [root.val] []
              (bfsAvoidInv_init (visitedFn a) ha_closed hroot_live_t hroot_not_ass)
              (Nat.le_refl _)
            rcases hbfs_avoid with ⟨_, hbfs_na, hbfs_reach, hbfs_complete, _⟩
            have ha2_eq_fn : visitedFn a2 = fun x => visitedFn a x || (comp1.val.map (·.val)).elem x := by
              funext x
              apply Bool.eq_iff_iff.mpr
              rw [h2_inv.ass_iff x]
              simp only [Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq, List.mem_map]
            have ha2_closed : ∀ u v, cRev.toGraph.Edge u v →
                visitedFn a2 u = true → visitedFn a2 v = true := by
              intro u v he hu
              rw [ha2_eq_fn] at hu ⊢
              simp only [Bool.or_eq_true, List.elem_eq_mem, decide_eq_true_eq] at hu ⊢
              rcases hu with hu_a | hu_c
              · exact Or.inl (ha_closed u v he hu_a)
              · by_cases hv_a : visitedFn a v = true
                · exact Or.inl hv_a
                · have hv_na : visitedFn a v = false := Bool.eq_false_iff.mpr hv_a
                  rw [hcomp1_eq] at hu_c ⊢
                  exact Or.inr (hbfs_complete v (Graph.Reachable.step (hbfs_reach u hu_c) he) hv_na)
            have hnext_t :
                sccCollectAux cRev.toGraph ((finish_order.val.map (·.val)).take p1.val).reverse
                  (visitedFn a2) (comps1.val.map (fun c => c.val.map (·.val))) = target := by
              rw [← hcur_t, htake_rev]
              simp only [sccCollectAux, hc_live_root, hb_true, hroot_not_ass, Bool.not_false,
                Bool.and_self, ↓reduceIte]
              rw [← hcomp1_eq, ← ha2_eq_fn, hcomps1_val, List.map_append, List.map_cons, List.map_nil]
            refine ⟨⟨by omega, h2_inv.ass_len,
              by rw [hcomps1_val, List.length_append, List.length_singleton]; omega,
              ha2_closed, hnext_t⟩, ?_⟩
            dsimp only [measure]; omega
        · simp only [hb_true, Bool.false_eq_true, ↓reduceIte]
          change ok (cont (a, comps, p1)) ⦃ _ ⦄
          rw [WP.spec_ok]
          have hbf : b_live = false := Bool.eq_false_iff.mpr hb_true
          exact hskip_post (by simp [hc_live_root, hbf])
      · simp only [hroot_n, ↓reduceIte]
        change ok (cont (a, comps, p1)) ⦃ _ ⦄
        rw [WP.spec_ok]
        have hroot_oob : ¬ root.val < live.val.length := by
          change ¬ root.val < n.val at hroot_n
          omega
        have hc_oob : cRev.toGraph.live root.val = false := by
          simp only [cRev, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, List.size_toArray]
          split
          · omega
          · rfl
        exact hskip_post (by simp [hc_oob])
    · simp only [hp_pos, ↓reduceIte, WP.spec_ok]
      have hp0 : p.val = 0 := by scalar_tac
      rw [← hcur_t, hp0, List.take_zero, List.reverse_nil]
      simp [sccCollectAux]
  · exact ⟨hpos, hass_len, hcomp_ct, hass_closed, rfl⟩

private theorem scc_collect_components_csr_total
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (finish_order : alloc.vec.Vec Std.Usize) :
    scc_collect_components_csr rev_offsets rev_edges live finish_order ⦃ res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ := by
  unfold scc_collect_components_csr
  by_cases hi : Slice.len rev_offsets ≤ Slice.len live
  · simp only [hi, ↓reduceIte, WP.spec_ok]
    simp [alloc.vec.Vec.new]
  · simp only [hi, ↓reduceIte]
    apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false (Slice.len live) rfl)
    intro assigned ⟨hassigned, _⟩
    have hn : (Slice.len live).val = live.val.length := rfl
    have h_ro : (Slice.len rev_offsets).val = rev_offsets.val.length := rfl
    have hoff : (Slice.len live).val < rev_offsets.val.length := by
      have : ¬ (Slice.len rev_offsets).val ≤ (Slice.len live).val := hi
      omega
    have hass_len : assigned.val.length = live.val.length := by
      rw [hassigned, List.length_replicate, hn]
    have hass_ct : (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)).val.length ≤ countTrue assigned.val := by
      simp [alloc.vec.Vec.new]
    exact scc_collect_outer_total rev_offsets rev_edges live finish_order (Slice.len live) hn hoff
      assigned (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize)) (alloc.vec.Vec.len finish_order)
      (by simp [alloc.vec.Vec.len]) hass_len
      (fun c hc => by simp [alloc.vec.Vec.new] at hc)
      (fun c hc => by simp [alloc.vec.Vec.new] at hc)
      (fun c hc => by simp [alloc.vec.Vec.new] at hc)
      (by simp [alloc.vec.Vec.new])
      (fun c hc => by simp [alloc.vec.Vec.new] at hc)
      hass_ct

private theorem scc_collect_components_csr_refines_spec
    (rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (finish_order : alloc.vec.Vec Std.Usize)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    scc_collect_components_csr rev_offsets rev_edges live finish_order ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        sccCollectAux (slicesToCsr rev_offsets rev_edges live).toGraph
          (finish_order.val.map (·.val)).reverse (fun _ => false) [] ⦄ := by
  unfold scc_collect_components_csr
  have hn : (Slice.len live).val = live.val.length := rfl
  have h_ro : (Slice.len rev_offsets).val = rev_offsets.val.length := rfl
  have hn_lt : ¬ Slice.len rev_offsets ≤ Slice.len live := by
    have hc1 := hcRev.1
    simp only [slicesToCsr, List.size_toArray, List.length_map] at hc1
    change ¬ (Slice.len rev_offsets).val ≤ (Slice.len live).val
    omega
  simp only [hn_lt, ↓reduceIte]
  apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false (Slice.len live) rfl)
  intro assigned ⟨hassigned, _⟩
  have hoff : (Slice.len live).val < rev_offsets.val.length := by
    have hc1 := hcRev.1
    simp only [slicesToCsr, List.size_toArray, List.length_map] at hc1
    omega
  have hass_len : assigned.val.length = live.val.length := by
    rw [hassigned, List.length_replicate, hn]
  have hass_fn : visitedFn assigned = fun _ => false := by
    funext x
    simp only [visitedFn, hassigned, List.length_replicate]
    split
    · simp
    · rfl
  have href := scc_collect_outer_refines rev_offsets rev_edges live finish_order
    (Slice.len live) hn hoff hcRev assigned (alloc.vec.Vec.new (alloc.vec.Vec Std.Usize))
    (alloc.vec.Vec.len finish_order) (by simp [alloc.vec.Vec.len]) hass_len
    (by simp [alloc.vec.Vec.new])
    (fun u v _ hu => by rw [hass_fn] at hu; simp at hu)
  apply WP.spec_mono href
  intro res hres
  rw [hres, hass_fn, List.take_of_length_le (by simp [alloc.vec.Vec.len])]
  simp [alloc.vec.Vec.new]

/-! ### Top-Level Theorems for Extracted `strongly_connected_components_csr` -/

/--
Total correctness and panic-freedom of the extracted Rust `strongly_connected_components_csr`
kernel: unconditionally returns nonempty, live, duplicate-free, pairwise-disjoint components.
-/
theorem scc_csr_total
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ := by
  unfold strongly_connected_components_csr
  by_cases hi : Slice.len offsets ≤ Slice.len live
  · simp only [hi, ↓reduceIte, WP.spec_ok]
    simp [alloc.vec.Vec.new]
  · simp only [hi, ↓reduceIte]
    by_cases hi1 : Slice.len rev_offsets ≤ Slice.len live
    · simp only [hi1, ↓reduceIte, WP.spec_ok]
      simp [alloc.vec.Vec.new]
    · simp only [hi1, ↓reduceIte]
      apply WP.spec_bind (scc_finish_order_csr_total offsets edges live)
      intro finish_order _
      exact scc_collect_components_csr_total rev_offsets rev_edges live finish_order

/--
Machine-checked refinement theorem: on well-formed forward and reverse CSR inputs,
extracted `strongly_connected_components_csr` returns the exact component lists
computed by `GraphinaVerification.stronglyConnectedComponentsCsr`.
-/
theorem scc_csr_refines_spec
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        stronglyConnectedComponentsCsr (slicesToCsr offsets edges live)
          (slicesToCsr rev_offsets rev_edges live) ⦄ := by
  unfold strongly_connected_components_csr
  have h_live : (Slice.len live).val = live.val.length := rfl
  have h_off : (Slice.len offsets).val = offsets.val.length := rfl
  have h_ro : (Slice.len rev_offsets).val = rev_offsets.val.length := rfl
  have hn_lt : ¬ Slice.len offsets ≤ Slice.len live := by
    have hc1 := hc.1
    simp only [slicesToCsr, List.size_toArray, List.length_map] at hc1
    change ¬ (Slice.len offsets).val ≤ (Slice.len live).val
    omega
  have hn_lt1 : ¬ Slice.len rev_offsets ≤ Slice.len live := by
    have hc1 := hcRev.1
    simp only [slicesToCsr, List.size_toArray, List.length_map] at hc1
    change ¬ (Slice.len rev_offsets).val ≤ (Slice.len live).val
    omega
  simp only [hn_lt, hn_lt1, ↓reduceIte]
  apply WP.spec_bind (scc_finish_order_csr_refines_spec offsets edges live hc)
  intro finish_order hfo
  apply WP.spec_mono (scc_collect_components_csr_refines_spec rev_offsets rev_edges live finish_order hcRev)
  intro res hres
  rw [hres, hfo]
  rfl

theorem scc_csr_nonempty
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), c ≠ [] ⦄ := by
  apply WP.spec_mono (scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev)
  intro res hres
  rw [hres]
  exact stronglyConnectedComponentsCsr_nonempty hc hcRev ht

theorem scc_csr_nodup
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), c.Nodup ⦄ := by
  apply WP.spec_mono (scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev)
  intro res hres
  rw [hres]
  exact stronglyConnectedComponentsCsr_nodup hc hcRev ht

theorem scc_csr_disjoint
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      (res.val.map (fun c => c.val.map (·.val))).Pairwise
        (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) ⦄ := by
  apply WP.spec_mono (scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev)
  intro res hres
  rw [hres]
  exact stronglyConnectedComponentsCsr_disjoint hc hcRev ht

theorem scc_csr_cover
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ u, (slicesToCsr offsets edges live).toGraph.live u = true ↔
        ∃ c ∈ res.val.map (fun c => c.val.map (·.val)), u ∈ c ⦄ := by
  apply WP.spec_mono (scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev)
  intro res hres
  rw [hres]
  exact stronglyConnectedComponentsCsr_cover hc hcRev ht

theorem scc_csr_same_iff_mutually_reachable
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), ∀ u ∈ c, ∀ v,
        v ∈ c ↔
          (slicesToCsr offsets edges live).toGraph.Reachable u v ∧
          (slicesToCsr offsets edges live).toGraph.Reachable v u ⦄ := by
  apply WP.spec_mono (scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev)
  intro res hres
  rw [hres]
  exact stronglyConnectedComponentsCsr_same_iff_mutually_reachable hc hcRev ht

theorem scc_csr_topological
    (offsets edges rev_offsets rev_edges : Slice Std.Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    strongly_connected_components_csr offsets edges rev_offsets rev_edges live ⦃ res =>
      (res.val.map (fun c => c.val.map (·.val))).Pairwise
        (fun c₁ c₂ => ∀ u ∈ c₁, ∀ v ∈ c₂,
          ¬ (slicesToCsr offsets edges live).toGraph.Reachable v u) ⦄ := by
  apply WP.spec_mono (scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev)
  intro res hres
  rw [hres]
  exact stronglyConnectedComponentsCsr_topological hc hcRev ht

end GraphinaVerification

end
