module

public import Aeneas
public import DfsCsr
public import GraphinaVerification.Dfs
public import GraphinaVerification.BfsCsrProof

@[expose] public section

namespace GraphinaVerification

open Aeneas Aeneas.Std Result ControlFlow
open GraphinaDfsCsr.traversal.algorithms

/-! ### Helper Lemmas for `DfsCsrProof` -/

private def stackRemEdges (edgeLen : Nat) (idxs : List Std.Usize) (sp : Nat) : Nat :=
  ((idxs.take sp).map (fun idx => edgeLen - idx.val)).sum

private theorem stackRemEdges_succ (edgeLen : Nat) (idxs : List Std.Usize) (k : Nat)
    (hk : k < idxs.length) :
    stackRemEdges edgeLen idxs (k + 1) =
      stackRemEdges edgeLen idxs k + (edgeLen - idxs[k].val) := by
  simp only [stackRemEdges, List.take_succ_eq_append_getElem hk, List.map_append,
    List.map_singleton, List.sum_append, List.sum_cons, List.sum_nil, Nat.add_zero]

private theorem stackRemEdges_set_lt (edgeLen : Nat) (idxs : List Std.Usize) (sp k : Nat)
    (v : Std.Usize) (hsp : sp ≤ idxs.length) (hk : k < sp)
    (hle : idxs[k].val + 1 ≤ edgeLen) (hv : v.val = idxs[k].val + 1) :
    stackRemEdges edgeLen (idxs.set k v) sp + 1 = stackRemEdges edgeLen idxs sp := by
  have hgen : ∀ (m : Nat), m ≤ sp →
      if k < m then
        stackRemEdges edgeLen (idxs.set k v) m + 1 = stackRemEdges edgeLen idxs m
      else
        stackRemEdges edgeLen (idxs.set k v) m = stackRemEdges edgeLen idxs m := by
    intro m hm
    induction m with
    | zero => simp [stackRemEdges]
    | succ m ih =>
        have ih' := ih (Nat.le_trans (Nat.le_succ m) hm)
        have hm_len : m < idxs.length := by omega
        have hm_set_len : m < (idxs.set k v).length := by simpa using hm_len
        rw [stackRemEdges_succ edgeLen (idxs.set k v) m hm_set_len,
          stackRemEdges_succ edgeLen idxs m hm_len]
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

private theorem stackRemEdges_set_top_and_push (edgeLen : Nat) (idxs : List Std.Usize)
    (sp : Nat) (v1 v2 : Std.Usize)
    (hsp_pos : 0 < sp) (hsp_lt : sp < idxs.length)
    (hle : idxs[sp - 1].val + 1 ≤ edgeLen) (hv1 : v1.val = idxs[sp - 1].val + 1) :
    stackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) (sp + 1) + 1 ≤
      stackRemEdges edgeLen idxs sp + edgeLen := by
  have h1 : stackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) (sp + 1) =
      stackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) sp +
        (edgeLen - (((idxs.set (sp - 1) v1).set sp v2)[sp]'(by simp; omega)).val) :=
    stackRemEdges_succ edgeLen _ sp (by simp; omega)
  have h2 : stackRemEdges edgeLen ((idxs.set (sp - 1) v1).set sp v2) sp =
      stackRemEdges edgeLen (idxs.set (sp - 1) v1) sp := by
    rw [stackRemEdges, stackRemEdges, List.take_set_of_le (Nat.le_refl sp)]
  have h3 := stackRemEdges_set_lt edgeLen idxs sp (sp - 1) v1
    (Nat.le_of_lt hsp_lt) (by omega) hle hv1
  omega

private theorem getElem_set_take_eq {α : Type _} (xs : List α) (k m : Nat) (v : α)
    (hm : m ≤ k) :
    (xs.set k v).take m = xs.take m :=
  List.take_set_of_le hm

/-! ### Loop Invariant for `dfs_csr_loop` -/

private structure DfsCsrInv (offsets : Slice Std.Usize) (live : Slice Bool)
    (vis : alloc.vec.Vec Bool) (ord stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (sp : Std.Usize) : Prop where
  vis_len : vis.val.length = live.val.length
  sn_len : stackNode.val.length = live.val.length
  si_len : stackIdx.val.length = live.val.length
  ord_count : ord.val.length = countTrue vis.val
  ord_live : ∀ x ∈ ord.val, x.val < live.val.length ∧ live.val[x.val]! = true
  ord_nodup : ord.val.Nodup
  vis_iff : ∀ x, visitedFn vis x = true ↔ ∃ y ∈ ord.val, y.val = x
  sp_le : sp.val ≤ ord.val.length
  frames_live : ∀ k (hk : k < sp.val),
    let u := stackNode.val[k]'(by have := countTrue_le_length vis.val; omega)
    u.val < live.val.length ∧ live.val[u.val]! = true

private theorem dfs_csr_loop_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (vis : alloc.vec.Vec Bool) (ord stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (sp : Std.Usize)
    (hinv : DfsCsrInv offsets live vis ord stackNode stackIdx sp) :
    dfs_csr_loop offsets edges live n vis ord stackNode stackIdx sp ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ := by
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, o, sn, si, s) => DfsCsrInv offsets live v o sn si s
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (v, _, _, si, s) =>
      (live.val.length - countTrue v.val) * (edges.val.length + 2) +
        stackRemEdges edges.val.length si.val s.val + s.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup)
    (fun (v, o, sn, si, s) => dfs_csr_loop.body offsets edges live n v o sn si s)
    (vis, ord, stackNode, stackIdx, sp)
  apply hloop
  · rintro ⟨v, o, sn, si, s⟩ hcur
    unfold dfs_csr_loop.body
    have ho_le_n : o.val.length ≤ live.val.length := by
      rw [hcur.ord_count, ← hcur.vis_len]
      exact countTrue_le_length v.val
    by_cases hs_pos : s > 0#usize
    · simp only [hs_pos, ↓reduceIte]
      have hs_val_pos : 0 < s.val := hs_pos
      have htop : s - 1#usize ⦃ top => top.val = s.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind htop
      intro top htop_eq
      have htop_sn : top.val < sn.length := by
        change top.val < sn.val.length
        have := hcur.sn_len; have := hcur.sp_le; omega
      have htop_si : top.val < si.length := by
        change top.val < si.val.length
        have := hcur.si_len; have := hcur.sp_le; omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec sn top htop_sn)
      intro u hu
      subst hu
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec si top htop_si)
      intro idx hidx
      subst hidx
      set u := sn.val[top.val]
      set idx := si.val[top.val]
      have hu_live : u.val < live.val.length ∧ live.val[u.val]! = true := by
        simpa [u] using hcur.frames_live top.val (by omega)
      have hu1 : u + 1#usize ⦃ i => i.val = u.val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i hi_eq
      have hi_off : i.val < offsets.length := by
        change i.val < offsets.val.length
        omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i hi_off)
      intro end_e _
      by_cases h1 : idx < end_e
      · simp only [h1, ↓reduceIte]
        have hlen_e : (Slice.len edges).val = edges.val.length := by simp [Slice.len]
        by_cases h2 : idx < Slice.len edges
        · simp only [h2, ↓reduceIte]
          have hidx_lt : idx.val < edges.val.length := by
            have : idx.val < (Slice.len edges).val := h2
            omega
          have hi2 : idx + 1#usize ⦃ i2 => i2.val = idx.val + 1 ⦄ := by
            have hmax : edges.val.length ≤ Usize.max := edges.property
            step; omega
          apply WP.spec_bind hi2
          intro i2 hi2_eq
          simp only [alloc.vec.Vec.index_mut_slice_index]
          apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si top htop_si)
          rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
          apply WP.spec_bind (Slice.index_usize_spec edges idx hidx_lt)
          intro w hw
          subst hw
          set w := edges.val[idx.val]
          by_cases hwn : w < n
          · simp only [hwn, ↓reduceIte]
            have hw_lt : w.val < live.val.length := by
              have : w.val < n.val := hwn
              omega
            apply WP.spec_bind (Slice.index_usize_spec live w hw_lt)
            intro b hb
            subst hb
            by_cases hblive : live.val[w.val] = true
            · simp only [hblive, ↓reduceIte]
              have hw_vis : w.val < v.length := by
                change w.val < v.val.length
                rw [hcur.vis_len]; exact hw_lt
              apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v w hw_vis)
              intro b1 hb1
              subst hb1
              have hw_vis_val : w.val < v.val.length := hw_vis
              by_cases hbvis : v.val[w.val]'hw_vis_val = true
              · simp only [hbvis, ↓reduceIte]
                change ok (cont (v, o, sn, si.set top i2, s)) ⦃ _ ⦄
                rw [WP.spec_ok]
                refine ⟨⟨hcur.vis_len, hcur.sn_len, by simp [hcur.si_len], hcur.ord_count,
                  hcur.ord_live, hcur.ord_nodup, hcur.vis_iff, hcur.sp_le, ?_⟩, ?_⟩
                · intro k hk; exact hcur.frames_live k hk
                · dsimp only [measure]
                  simp only [alloc.vec.Vec.set_val_eq]
                  have hrem := stackRemEdges_set_lt edges.val.length si.val s.val top.val i2
                    (by rw [hcur.si_len]; have := hcur.sp_le; omega) (by omega)
                    (by simpa [idx] using hidx_lt) (by simpa [idx] using hi2_eq)
                  omega
              · have hbvis_f : v.val[w.val]'hw_vis_val = false := Bool.eq_false_iff.mpr hbvis
                simp only [hbvis_f, Bool.false_eq_true, ↓reduceIte]
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v w hw_vis)
                rintro ⟨_, index_mut_back1⟩ ⟨_, rfl⟩
                have hpush_len : o.val.length < Usize.max := by
                  have hct := countTrue_set_true_of_false v.val w.val hw_vis_val hbvis_f
                  have hle := countTrue_le_length (v.val.set w.val true)
                  simp only [List.length_set] at hle
                  have hlive_max : live.val.length ≤ Usize.max := live.property
                  have hvis_l : v.val.length = live.val.length := hcur.vis_len
                  have hord_c : o.val.length = countTrue v.val := hcur.ord_count
                  omega
                apply WP.spec_bind (alloc.vec.Vec.push_spec o w hpush_len)
                intro o1 ho1
                have hsp_sn : s.val < sn.length := by
                  change s.val < sn.val.length
                  have hct := countTrue_set_true_of_false v.val w.val hw_vis_val hbvis_f
                  have hle := countTrue_le_length (v.val.set w.val true)
                  simp only [List.length_set] at hle
                  have := hcur.sn_len; have := hcur.vis_len; have := hcur.ord_count; have := hcur.sp_le
                  omega
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec sn s hsp_sn)
                rintro ⟨_, index_mut_back2⟩ ⟨_, rfl⟩
                have hw_off : w.val < offsets.length := by
                  change w.val < offsets.val.length; omega
                apply WP.spec_bind (Slice.index_usize_spec offsets w hw_off)
                intro i3 _
                have hsp_si : s.val < (si.set top i2).length := by
                  change s.val < (si.set top i2).val.length
                  simp only [alloc.vec.Vec.set_val_eq, List.length_set]
                  have := hcur.si_len
                  have hsn_lt : s.val < sn.val.length := by simpa using hsp_sn
                  have := hcur.sn_len
                  omega
                apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec (si.set top i2) s hsp_si)
                rintro ⟨_, index_mut_back3⟩ ⟨_, rfl⟩
                have hs1 : s + 1#usize ⦃ sp1 => sp1.val = s.val + 1 ⦄ := by
                  have hmax : live.val.length ≤ Usize.max := live.property
                  have hsn_lt : s.val < sn.val.length := by simpa using hsp_sn
                  have hs_lt_live : s.val < live.val.length := hcur.sn_len ▸ hsn_lt
                  have hs_max : s.val + 1 ≤ Usize.max := Nat.le_trans hs_lt_live hmax
                  apply WP.spec_mono (Usize.add_spec hs_max)
                  intro _ h
                  exact h
                apply WP.spec_bind hs1
                intro sp1 hsp1_eq
                change ok (cont (v.set w true, o1, sn.set s w, (si.set top i2).set s i3, sp1)) ⦃ _ ⦄
                rw [WP.spec_ok]
                have hct := countTrue_set_true_of_false v.val w.val hw_vis_val hbvis_f
                have hw_not_mem : w ∉ o.val := by
                  intro hm
                  have := (hcur.vis_iff w.val).mpr ⟨w, hm, rfl⟩
                  simp [visitedFn, hw_vis_val, hbvis_f] at this
                have hinv1 : DfsCsrInv offsets live (v.set w true) o1 (sn.set s w)
                    ((si.set top i2).set s i3) sp1 := by
                  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
                  · simp [hcur.vis_len]
                  · simp [hcur.sn_len]
                  · simp [hcur.si_len]
                  · simp [ho1, hcur.ord_count, hct]
                  · intro x hx
                    rw [ho1] at hx
                    rcases List.mem_append.mp hx with hx | hxs
                    · exact hcur.ord_live x hx
                    · simp only [List.mem_singleton] at hxs; subst hxs
                      exact ⟨hw_lt, by simp [hw_lt, hblive]⟩
                  · rw [ho1]
                    exact List.nodup_append.mpr ⟨hcur.ord_nodup, List.nodup_singleton w,
                      fun a ha b hb hab => by simp at hb; subst hb hab; exact hw_not_mem ha⟩
                  · intro x
                    rw [visitedFn_set_eq hw_vis_val, ho1]
                    constructor
                    · intro hx
                      split at hx
                      · rename_i heq; subst heq; exact ⟨w, by simp, rfl⟩
                      · rcases (hcur.vis_iff x).mp hx with ⟨y, hy, rfl⟩
                        exact ⟨y, by simp [hy], rfl⟩
                    · rintro ⟨y, hy, rfl⟩
                      rcases List.mem_append.mp hy with hy | hys
                      · split
                        · rfl
                        · exact (hcur.vis_iff y.val).mpr ⟨y, hy, rfl⟩
                      · simp only [List.mem_singleton] at hys; subst hys; simp
                  · rw [hsp1_eq, ho1, List.length_append, List.length_singleton]
                    have := hcur.sp_le; omega
                  · intro k hk
                    rw [hsp1_eq] at hk
                    simp only [alloc.vec.Vec.set_val_eq]
                    by_cases hks : k = s.val
                    · subst hks
                      rw [List.getElem_set_self]
                      exact ⟨hw_lt, by simp [hw_lt, hblive]⟩
                    · rw [List.getElem_set_ne (Ne.symm hks)]
                      have := hcur.sn_len
                      exact hcur.frames_live k (by omega)
                refine ⟨hinv1, ?_⟩
                dsimp only [measure]
                simp only [alloc.vec.Vec.set_val_eq]
                rw [hct, hsp1_eq]
                have hrem := stackRemEdges_set_top_and_push edges.val.length si.val s.val i2 i3
                  hs_val_pos (by rw [hcur.si_len]; have hsn_lt : s.val < sn.val.length := hsp_sn; rw [hcur.sn_len] at hsn_lt; exact hsn_lt)
                  (by simpa [idx, htop_eq] using hidx_lt) (by simpa [idx, htop_eq] using hi2_eq)
                have hrem' : stackRemEdges edges.val.length ((si.val.set top.val i2).set s.val i3)
                    (s.val + 1) + 1 ≤ stackRemEdges edges.val.length si.val s.val + edges.val.length := by
                  simpa [htop_eq] using hrem
                have hct_le : countTrue v.val < live.val.length := by
                  have hle := countTrue_le_length (v.val.set w.val true)
                  simp only [List.length_set] at hle
                  rw [hct, hcur.vis_len] at hle
                  exact hle
                have hmul : (live.val.length - (countTrue v.val + 1)) * (edges.val.length + 2) +
                    (edges.val.length + 2) =
                    (live.val.length - countTrue v.val) * (edges.val.length + 2) := by
                  have : live.val.length - countTrue v.val =
                      (live.val.length - (countTrue v.val + 1)) + 1 := by omega
                  rw [this, Nat.add_mul, Nat.one_mul]
                omega
            · have hblive_f : live.val[w.val] = false := Bool.eq_false_iff.mpr hblive
              simp only [hblive_f, Bool.false_eq_true, ↓reduceIte]
              change ok (cont (v, o, sn, si.set top i2, s)) ⦃ _ ⦄
              rw [WP.spec_ok]
              refine ⟨⟨hcur.vis_len, hcur.sn_len, by simp [hcur.si_len], hcur.ord_count,
                hcur.ord_live, hcur.ord_nodup, hcur.vis_iff, hcur.sp_le, ?_⟩, ?_⟩
              · intro k hk; exact hcur.frames_live k hk
              · dsimp only [measure]
                simp only [alloc.vec.Vec.set_val_eq]
                have hrem := stackRemEdges_set_lt edges.val.length si.val s.val top.val i2
                  (by rw [hcur.si_len]; have := hcur.sp_le; omega) (by omega)
                  (by simpa [idx] using hidx_lt) (by simpa [idx] using hi2_eq)
                omega
          · simp only [hwn, ↓reduceIte]
            rw [WP.spec_ok]
            refine ⟨⟨hcur.vis_len, hcur.sn_len, by simp [hcur.si_len], hcur.ord_count,
              hcur.ord_live, hcur.ord_nodup, hcur.vis_iff, hcur.sp_le, ?_⟩, ?_⟩
            · intro k hk; exact hcur.frames_live k hk
            · dsimp only [measure]
              simp only [alloc.vec.Vec.set_val_eq]
              have hrem := stackRemEdges_set_lt edges.val.length si.val s.val top.val i2
                (by rw [hcur.si_len]; have := hcur.sp_le; omega) (by omega)
                (by simpa [idx] using hidx_lt) (by simpa [idx] using hi2_eq)
              omega
        · simp only [h2, ↓reduceIte]
          change ok (cont (v, o, sn, si, top)) ⦃ _ ⦄
          rw [WP.spec_ok]
          refine ⟨⟨hcur.vis_len, hcur.sn_len, hcur.si_len, hcur.ord_count,
            hcur.ord_live, hcur.ord_nodup, hcur.vis_iff,
            by have := hcur.sp_le; omega,
            fun k hk => hcur.frames_live k (by omega)⟩, ?_⟩
          dsimp only [measure]
          have hpop := stackRemEdges_succ edges.val.length si.val top.val
            (by rw [hcur.si_len]; have := hcur.sp_le; omega)
          have htop1 : top.val + 1 = s.val := by omega
          rw [htop1] at hpop
          omega
      · simp only [h1, ↓reduceIte]
        change ok (cont (v, o, sn, si, top)) ⦃ _ ⦄
        rw [WP.spec_ok]
        refine ⟨⟨hcur.vis_len, hcur.sn_len, hcur.si_len, hcur.ord_count,
          hcur.ord_live, hcur.ord_nodup, hcur.vis_iff,
          by have := hcur.sp_le; omega,
          fun k hk => hcur.frames_live k (by omega)⟩, ?_⟩
        dsimp only [measure]
        have hpop := stackRemEdges_succ edges.val.length si.val top.val
          (by rw [hcur.si_len]; have := hcur.sp_le; omega)
        have htop1 : top.val + 1 = s.val := by omega
        rw [htop1] at hpop
        omega
    · simp only [hs_pos, ↓reduceIte, WP.spec_ok]
      exact ⟨ho_le_n, hcur.ord_live, hcur.ord_nodup⟩
  · exact hinv

private def stackFrames (c : CsrGraph) (sn si : List Std.Usize) (sp : Nat) :
    List (Nat × List Nat) :=
  ((List.range sp).reverse).map (fun k =>
    let u := (sn[k]!).val
    let idx := (si[k]!).val
    (u, sliceList c.edges idx (c.offsets[u + 1]!)))

private theorem stackFrames_succ (c : CsrGraph) (sn si : List Std.Usize) (top : Nat) :
    stackFrames c sn si (top + 1) =
      ((sn[top]!).val, sliceList c.edges (si[top]!).val (c.offsets[(sn[top]!).val + 1]!)) ::
        stackFrames c sn si top := by
  simp only [stackFrames, List.range_succ, List.reverse_append, List.reverse_cons,
    List.reverse_nil, List.nil_append, List.singleton_append, List.map_cons]

private theorem stackFrames_congr (c : CsrGraph) (sn₁ sn₂ si₁ si₂ : List Std.Usize) (sp : Nat)
    (hsn : ∀ k, k < sp → sn₁[k]! = sn₂[k]!)
    (hsi : ∀ k, k < sp → si₁[k]! = si₂[k]!) :
    stackFrames c sn₁ si₁ sp = stackFrames c sn₂ si₂ sp := by
  simp only [stackFrames]
  apply List.map_congr_left
  intro k hk
  have hlt : k < sp := List.mem_range.mp (List.mem_reverse.mp hk)
  rw [hsn k hlt, hsi k hlt]

private theorem dfs_csr_loop_refines
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (n : Std.Usize)
    (hn : n.val = live.val.length)
    (hoff : n.val < offsets.val.length)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (vis : alloc.vec.Vec Bool) (ord stackNode stackIdx : alloc.vec.Vec Std.Usize)
    (sp : Std.Usize)
    (hinv : DfsCsrInv offsets live vis ord stackNode stackIdx sp)
    (target : List Nat)
    (htarget : ∀ f,
      unvisitedCost (slicesToCsr offsets edges live).toGraph (visitedFn vis) +
        stackCost (stackFrames (slicesToCsr offsets edges live) stackNode.val stackIdx.val sp.val) ≤ f →
      dfsLoop (slicesToCsr offsets edges live).toGraph f (visitedFn vis)
        (stackFrames (slicesToCsr offsets edges live) stackNode.val stackIdx.val sp.val)
        (ord.val.map (·.val)) = target) :
    dfs_csr_loop offsets edges live n vis ord stackNode stackIdx sp ⦃ res =>
      res.val.map (·.val) = target ⦄ := by
  let c := slicesToCsr offsets edges live
  have hwf : c.toGraph.WellFormed := CsrGraph.toGraph_wellFormed hc
  let inv : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Prop :=
    fun (v, o, sn, si, s) =>
      DfsCsrInv offsets live v o sn si s ∧
      (∀ f,
        unvisitedCost c.toGraph (visitedFn v) +
          stackCost (stackFrames c sn.val si.val s.val) ≤ f →
        dfsLoop c.toGraph f (visitedFn v) (stackFrames c sn.val si.val s.val)
          (o.val.map (·.val)) = target)
  let measure : (alloc.vec.Vec Bool × alloc.vec.Vec Std.Usize ×
      alloc.vec.Vec Std.Usize × alloc.vec.Vec Std.Usize × Std.Usize) → Nat :=
    fun (v, _, _, si, s) =>
      (live.val.length - countTrue v.val) * (edges.val.length + 2) +
        stackRemEdges edges.val.length si.val s.val + s.val
  have hloop := loop.spec_decr_nat measure inv
    (fun res => res.val.map (·.val) = target)
    (fun (v, o, sn, si, s) => dfs_csr_loop.body offsets edges live n v o sn si s)
    (vis, ord, stackNode, stackIdx, sp)
  apply hloop
  · rintro ⟨v, o, sn, si, s⟩ ⟨hcur, hcur_target⟩
    unfold dfs_csr_loop.body
    have ho_le_n : o.val.length ≤ live.val.length := by
      rw [hcur.ord_count, ← hcur.vis_len]
      exact countTrue_le_length v.val
    by_cases hs_pos : s > 0#usize
    · simp only [hs_pos, ↓reduceIte]
      have hs_val_pos : 0 < s.val := hs_pos
      have htop : s - 1#usize ⦃ top => top.val = s.val - 1 ⦄ := by
        step; omega
      apply WP.spec_bind htop
      intro top htop_eq
      have htop_sn : top.val < sn.length := by
        change top.val < sn.val.length
        have := hcur.sn_len; have := hcur.sp_le; omega
      have htop_si : top.val < si.length := by
        change top.val < si.val.length
        have := hcur.si_len; have := hcur.sp_le; omega
      simp only [alloc.vec.Vec.index_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec sn top htop_sn)
      intro u hu
      subst hu
      apply WP.spec_bind (alloc.vec.Vec.index_usize_spec si top htop_si)
      intro idx hidx
      subst hidx
      set u := sn.val[top.val]
      set idx := si.val[top.val]
      have hu_live : u.val < live.val.length ∧ live.val[u.val]! = true := by
        simpa [u] using hcur.frames_live top.val (by omega)
      have hu1 : u + 1#usize ⦃ i => i.val = u.val + 1 ⦄ := by
        have hmax : offsets.val.length ≤ Usize.max := offsets.property
        step; omega
      apply WP.spec_bind hu1
      intro i hi_eq
      have hi_off : i.val < offsets.length := by
        change i.val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets i hi_off)
      intro end_e hend_e
      have htop1 : top.val + 1 = s.val := by omega
      have hc_off_u1 : c.offsets[u.val + 1]! = end_e.val := by
        have hsz : u.val + 1 < c.offsets.size := by
          simp [c, slicesToCsr]; omega
        rw [getElem!_pos c.offsets (u.val + 1) hsz]
        simp [c, slicesToCsr, hend_e, hi_eq]
      have hsn_top_eq : (sn.val[top.val]!).val = u.val := by
        rw [getElem!_pos sn.val top.val (by change top.val < sn.length; exact htop_sn)]
      have hsi_top_eq : (si.val[top.val]!).val = idx.val := by
        rw [getElem!_pos si.val top.val (by change top.val < si.length; exact htop_si)]
      have hframes_s : stackFrames c sn.val si.val s.val =
          (u.val, sliceList c.edges idx.val end_e.val) :: stackFrames c sn.val si.val top.val := by
        rw [← htop1, stackFrames_succ, hsn_top_eq, hsi_top_eq, hc_off_u1]
      have hend_le_edges : end_e.val ≤ edges.val.length := by
        have hc_sz : u.val + 1 < c.offsets.size := by simp [c, slicesToCsr]; omega
        have hc_le := hc.2.2.1 (u.val + 1) hc_sz
        rw [getElem!_pos c.offsets (u.val + 1) hc_sz] at hc_le
        simpa [c, slicesToCsr, hend_e, hi_eq] using hc_le
      by_cases h1 : idx < end_e
      · simp only [h1, ↓reduceIte]
        have hidx_lt : idx.val < edges.val.length := by
          have : idx.val < end_e.val := h1
          omega
        have h2 : idx < Slice.len edges := by
          simp [Slice.len]; exact hidx_lt
        simp only [h2, ↓reduceIte]
        have hi2 : idx + 1#usize ⦃ i2 => i2.val = idx.val + 1 ⦄ := by
          have hmax : edges.val.length ≤ Usize.max := edges.property
          step; omega
        apply WP.spec_bind hi2
        intro i2 hi2_eq
        simp only [alloc.vec.Vec.index_mut_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec si top htop_si)
        rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
        apply WP.spec_bind (Slice.index_usize_spec edges idx hidx_lt)
        intro w hw
        have hslice_cons : sliceList c.edges idx.val end_e.val =
            w.val :: sliceList c.edges i2.val end_e.val := by
          have hs := sliceList_succ_of_lt (xs := c.edges) (idx := idx.val) (hi := end_e.val)
            h1 (by simp [c, slicesToCsr]; exact hidx_lt)
          rw [hs, hi2_eq]
          congr 1
          simp [c, slicesToCsr, hw]
        have hframes_si2 : stackFrames c sn.val (si.set top i2).val s.val =
            (u.val, sliceList c.edges i2.val end_e.val) :: stackFrames c sn.val si.val top.val := by
          rw [← htop1, stackFrames_succ]
          have hsn_t : ((sn.val[top.val]!).val) = u.val := hsn_top_eq
          have hsi_t : (((si.set top i2).val[top.val]!).val) = i2.val := by
            simp only [alloc.vec.Vec.set_val_eq]
            have hsi_top : top.val < si.val.length := htop_si
            rw [getElem!_pos (si.val.set top.val i2) top.val (by simpa using hsi_top),
              List.getElem_set_self]
          rw [hsn_t, hsi_t, hc_off_u1]
          congr 1
          apply stackFrames_congr
          · intro _ _; rfl
          · intro k hk
            simp only [alloc.vec.Vec.set_val_eq]
            have hsi_top : top.val < si.val.length := htop_si
            have hkl : k < si.val.length := by omega
            rw [getElem!_pos (si.val.set top.val i2) k (by simpa using hkl),
              getElem!_pos si.val k hkl, List.getElem_set_ne (by omega)]
        by_cases hwn : w < n
        · simp only [hwn, ↓reduceIte]
          have hw_lt : w.val < live.val.length := by
            have : w.val < n.val := hwn; omega
          apply WP.spec_bind (Slice.index_usize_spec live w hw_lt)
          intro b hb
          subst hb
          by_cases hblive : live.val[w.val] = true
          · simp only [hblive, ↓reduceIte]
            have hw_vis : w.val < v.length := by
              change w.val < v.val.length; rw [hcur.vis_len]; exact hw_lt
            apply WP.spec_bind (alloc.vec.Vec.index_usize_spec v w hw_vis)
            intro b1 hb1
            subst hb1
            have hw_vis_val : w.val < v.val.length := hw_vis
            by_cases hbvis : v.val[w.val]'hw_vis_val = true
            · simp only [hbvis, ↓reduceIte]
              change ok (cont (v, o, sn, si.set top i2, s)) ⦃ _ ⦄
              rw [WP.spec_ok]
              refine ⟨⟨⟨hcur.vis_len, hcur.sn_len, by simp [hcur.si_len], hcur.ord_count,
                hcur.ord_live, hcur.ord_nodup, hcur.vis_iff, hcur.sp_le,
                fun k hk => hcur.frames_live k hk⟩, ?_⟩, ?_⟩
              · intro f hf
                have hcost : unvisitedCost c.toGraph (visitedFn v) +
                    stackCost (stackFrames c sn.val si.val s.val) ≤ f + 1 := by
                  rw [hframes_s, hslice_cons]
                  rw [hframes_si2] at hf
                  simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf ⊢
                  omega
                have hstep := hcur_target (f + 1) hcost
                rw [hframes_s, hslice_cons] at hstep
                have hcond_f : (c.toGraph.live w.val && !visitedFn v w.val) = false := by
                  simp [visitedFn, hw_vis_val, hbvis]
                simp only [dfsLoop, hcond_f, Bool.false_eq_true, ↓reduceIte] at hstep
                rw [← hframes_si2] at hstep
                exact hstep
              · dsimp only [measure]
                simp only [alloc.vec.Vec.set_val_eq]
                have hrem := stackRemEdges_set_lt edges.val.length si.val s.val top.val i2
                  (by rw [hcur.si_len]; have := hcur.sp_le; omega) (by omega)
                  (by simpa [idx] using hidx_lt) (by simpa [idx] using hi2_eq)
                omega
            · have hbvis_f : v.val[w.val]'hw_vis_val = false := Bool.eq_false_iff.mpr hbvis
              simp only [hbvis_f, Bool.false_eq_true, ↓reduceIte]
              apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec v w hw_vis)
              rintro ⟨_, index_mut_back1⟩ ⟨_, rfl⟩
              have hpush_len : o.val.length < Usize.max := by
                have hct := countTrue_set_true_of_false v.val w.val hw_vis_val hbvis_f
                have hle := countTrue_le_length (v.val.set w.val true)
                simp only [List.length_set] at hle
                have hlive_max : live.val.length ≤ Usize.max := live.property
                have hvis_l : v.val.length = live.val.length := hcur.vis_len
                have hord_c : o.val.length = countTrue v.val := hcur.ord_count
                omega
              apply WP.spec_bind (alloc.vec.Vec.push_spec o w hpush_len)
              intro o1 ho1
              have hsp_sn : s.val < sn.length := by
                change s.val < sn.val.length
                have hct := countTrue_set_true_of_false v.val w.val hw_vis_val hbvis_f
                have hle := countTrue_le_length (v.val.set w.val true)
                simp only [List.length_set] at hle
                have := hcur.sn_len; have := hcur.vis_len; have := hcur.ord_count; have := hcur.sp_le
                omega
              apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec sn s hsp_sn)
              rintro ⟨_, index_mut_back2⟩ ⟨_, rfl⟩
              have hw_off : w.val < offsets.length := by
                change w.val < offsets.val.length; omega
              apply WP.spec_bind (Slice.index_usize_spec offsets w hw_off)
              intro i3 hi3
              have hsp_si : s.val < (si.set top i2).length := by
                change s.val < (si.set top i2).val.length
                simp only [alloc.vec.Vec.set_val_eq, List.length_set]
                have := hcur.si_len; have := hcur.sp_le
                have hsn_lt : s.val < sn.val.length := hsp_sn
                have := hcur.sn_len
                omega
              apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec (si.set top i2) s hsp_si)
              rintro ⟨_, index_mut_back3⟩ ⟨_, rfl⟩
              have hs1 : s + 1#usize ⦃ sp1 => sp1.val = s.val + 1 ⦄ := by
                have hmax : live.val.length ≤ Usize.max := live.property
                have hsn_lt : s.val < sn.val.length := by simpa using hsp_sn
                have hs_lt_live : s.val < live.val.length := hcur.sn_len ▸ hsn_lt
                have hs_max : s.val + 1 ≤ Usize.max := by omega
                apply WP.spec_mono (Usize.add_spec hs_max)
                intro _ h
                exact h
              apply WP.spec_bind hs1
              intro sp1 hsp1_eq
              change ok (cont (v.set w true, o1, sn.set s w, (si.set top i2).set s i3, sp1)) ⦃ _ ⦄
              rw [WP.spec_ok]
              have hct := countTrue_set_true_of_false v.val w.val hw_vis_val hbvis_f
              have hw_not_mem : w ∉ o.val := by
                intro hm
                have := (hcur.vis_iff w.val).mpr ⟨w, hm, rfl⟩
                simp [visitedFn, hw_vis_val, hbvis_f] at this
              have hinv1 : DfsCsrInv offsets live (v.set w true) o1 (sn.set s w)
                  ((si.set top i2).set s i3) sp1 := by
                refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
                · simp [hcur.vis_len]
                · simp [hcur.sn_len]
                · simp [hcur.si_len]
                · simp [ho1, hcur.ord_count, hct]
                · intro x hx
                  rw [ho1] at hx
                  rcases List.mem_append.mp hx with hx | hxs
                  · exact hcur.ord_live x hx
                  · simp only [List.mem_singleton] at hxs; subst hxs
                    exact ⟨hw_lt, by simp [hw_lt, hblive]⟩
                · rw [ho1]
                  exact List.nodup_append.mpr ⟨hcur.ord_nodup, List.nodup_singleton w,
                    fun a ha b hb hab => by simp at hb; subst hb hab; exact hw_not_mem ha⟩
                · intro x
                  rw [visitedFn_set_eq hw_vis_val, ho1]
                  constructor
                  · intro hx
                    split at hx
                    · rename_i heq; subst heq; exact ⟨w, by simp, rfl⟩
                    · rcases (hcur.vis_iff x).mp hx with ⟨y, hy, rfl⟩
                      exact ⟨y, by simp [hy], rfl⟩
                  · rintro ⟨y, hy, rfl⟩
                    rcases List.mem_append.mp hy with hy | hys
                    · split
                      · rfl
                      · exact (hcur.vis_iff y.val).mpr ⟨y, hy, rfl⟩
                    · simp only [List.mem_singleton] at hys; subst hys; simp
                · rw [hsp1_eq, ho1, List.length_append, List.length_singleton]
                  have := hcur.sp_le; omega
                · intro k hk
                  rw [hsp1_eq] at hk
                  simp only [alloc.vec.Vec.set_val_eq]
                  by_cases hks : k = s.val
                  · subst hks
                    rw [List.getElem_set_self]
                    exact ⟨hw_lt, by simp [hw_lt, hblive]⟩
                  · rw [List.getElem_set_ne (Ne.symm hks)]
                    have := hcur.sn_len
                    exact hcur.frames_live k (by omega)
              refine ⟨⟨hinv1, ?_⟩, ?_⟩
              · intro f hf
                have hframes_push :
                    stackFrames c (sn.set s w).val ((si.set top i2).set s i3).val sp1.val =
                      (w.val, c.toGraph.neighbors w.val) ::
                        (u.val, sliceList c.edges i2.val end_e.val) ::
                        stackFrames c sn.val si.val top.val := by
                  rw [hsp1_eq, stackFrames_succ]
                  have hsn_s : (((sn.set s w).val[s.val]!).val) = w.val := by
                    simp only [alloc.vec.Vec.set_val_eq]
                    have hsn_s_lt : s.val < sn.val.length := hsp_sn
                    rw [getElem!_pos (sn.val.set s.val w) s.val (by simpa using hsn_s_lt),
                      List.getElem_set_self]
                  have hsi_s : ((((si.set top i2).set s i3).val[s.val]!).val) = i3.val := by
                    simp only [alloc.vec.Vec.set_val_eq]
                    have hsi_s_lt : s.val < (si.set top i2).val.length := hsp_si
                    rw [getElem!_pos ((si.val.set top.val i2).set s.val i3) s.val
                      (by simp at hsi_s_lt; simpa using hsi_s_lt),
                      List.getElem_set_self]
                  have hc_off_w1 : c.offsets[w.val + 1]! = min offsets.val[w.val + 1].val edges.val.length := by
                    have hw1_off : w.val + 1 < offsets.val.length := by omega
                    have hc_sz : w.val + 1 < c.offsets.size := by simp [c, slicesToCsr]; exact hw1_off
                    have hc_le := hc.2.2.1 (w.val + 1) hc_sz
                    rw [getElem!_pos c.offsets (w.val + 1) hc_sz] at hc_le ⊢
                    have hc_le' : offsets.val[w.val + 1].val ≤ edges.val.length := by
                      simpa [c, slicesToCsr] using hc_le
                    simp [c, slicesToCsr, Nat.min_eq_left hc_le']
                  have hnbrs_w : sliceList c.edges i3.val (c.offsets[w.val + 1]!) = c.toGraph.neighbors w.val := by
                    rw [hc_off_w1]
                    have hi3_eq : i3.val = offsets.val[w.val].val := by simp [hi3]
                    rw [hi3_eq]
                    apply sliceList_to_graph_neighbors (by omega)
                    have hc_sz : w.val + 1 < c.offsets.size := by simp [c, slicesToCsr]; omega
                    have hc_le := hc.2.2.1 (w.val + 1) hc_sz
                    rw [getElem!_pos c.offsets (w.val + 1) hc_sz] at hc_le
                    simpa [c, slicesToCsr] using hc_le
                  rw [hsn_s, hsi_s, hnbrs_w]
                  congr 1
                  rw [← hframes_si2]
                  rw [← htop1]
                  apply stackFrames_congr
                  · intro k hk
                    simp only [alloc.vec.Vec.set_val_eq]
                    have hsn_s_lt : s.val < sn.val.length := hsp_sn
                    have hkl : k < sn.val.length := by omega
                    rw [getElem!_pos (sn.val.set s.val w) k (by simpa using hkl),
                      getElem!_pos sn.val k hkl, List.getElem_set_ne (by omega)]
                  · intro k hk
                    simp only [alloc.vec.Vec.set_val_eq]
                    have hsi_s_lt : s.val < (si.set top i2).val.length := hsp_si
                    have hkl : k < (si.set top i2).val.length := by omega
                    rw [getElem!_pos ((si.val.set top.val i2).set s.val i3) k (by simpa using hkl),
                      getElem!_pos (si.val.set top.val i2) k (by simpa using hkl),
                      List.getElem_set_ne (by omega)]
                have hvis_fn_eq : visitedFn (v.set w true) = fun x => if x = w.val then true else visitedFn v x := by
                  funext x; exact visitedFn_set_eq hw_vis_val x
                have hw_glive : c.toGraph.live w.val = true := by
                  simp [c, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hw_lt, hblive]
                have hw_not_vis : visitedFn v w.val = false := by
                  simp [visitedFn, hw_vis_val, hbvis_f]
                have huc := unvisitedCost_set_true c.toGraph (visitedFn v)
                  (hwf.1 w.val hw_glive) hw_not_vis
                have hcost : unvisitedCost c.toGraph (visitedFn v) +
                    stackCost (stackFrames c sn.val si.val s.val) ≤ f + 2 := by
                  rw [hframes_push, hvis_fn_eq] at hf
                  rw [hframes_s, hslice_cons]
                  simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf ⊢
                  omega
                have hstep := hcur_target (f + 2) hcost
                rw [hframes_s, hslice_cons] at hstep
                have hcond_t : (c.toGraph.live w.val && !visitedFn v w.val) = true := by
                  simp [hw_glive, hw_not_vis]
                simp only [dfsLoop, hcond_t, ↓reduceIte] at hstep
                have ho1_map : o1.val.map (·.val) = o.val.map (·.val) ++ [w.val] := by
                  simp [ho1]
                rw [hframes_push, hvis_fn_eq, ho1_map]
                have hf_irrel : unvisitedCost c.toGraph (fun x => if x = w.val then true else visitedFn v x) +
                    stackCost ((w.val, c.toGraph.neighbors w.val) ::
                      (u.val, sliceList c.edges i2.val end_e.val) ::
                      stackFrames c sn.val si.val top.val) ≤ f := by
                  rw [hframes_push, hvis_fn_eq] at hf
                  exact hf
                have hf_irrel1 : unvisitedCost c.toGraph (fun x => if x = w.val then true else visitedFn v x) +
                    stackCost ((w.val, c.toGraph.neighbors w.val) ::
                      (u.val, sliceList c.edges i2.val end_e.val) ::
                      stackFrames c sn.val si.val top.val) ≤ f + 1 := by omega
                rw [dfsLoop_fuel_irrel hwf f (f + 1) _ _ _ hf_irrel hf_irrel1]
                exact hstep
              · dsimp only [measure]
                simp only [alloc.vec.Vec.set_val_eq]
                rw [hct, hsp1_eq]
                have hrem := stackRemEdges_set_top_and_push edges.val.length si.val s.val i2 i3
                  hs_val_pos (by rw [hcur.si_len]; have hsn_lt : s.val < sn.val.length := hsp_sn; rw [hcur.sn_len] at hsn_lt; exact hsn_lt)
                  (by simpa [idx, htop_eq] using hidx_lt) (by simpa [idx, htop_eq] using hi2_eq)
                have hrem' : stackRemEdges edges.val.length ((si.val.set top.val i2).set s.val i3)
                    (s.val + 1) + 1 ≤ stackRemEdges edges.val.length si.val s.val + edges.val.length := by
                  simpa [htop_eq] using hrem
                have hct_le : countTrue v.val < live.val.length := by
                  have hle := countTrue_le_length (v.val.set w.val true)
                  simp only [List.length_set] at hle
                  rw [hct, hcur.vis_len] at hle
                  exact hle
                have hmul : (live.val.length - (countTrue v.val + 1)) * (edges.val.length + 2) +
                    (edges.val.length + 2) =
                    (live.val.length - countTrue v.val) * (edges.val.length + 2) := by
                  have : live.val.length - countTrue v.val =
                      (live.val.length - (countTrue v.val + 1)) + 1 := by omega
                  rw [this, Nat.add_mul, Nat.one_mul]
                omega
          · have hblive_f : live.val[w.val] = false := Bool.eq_false_iff.mpr hblive
            simp only [hblive_f, Bool.false_eq_true, ↓reduceIte]
            change ok (cont (v, o, sn, si.set top i2, s)) ⦃ _ ⦄
            rw [WP.spec_ok]
            refine ⟨⟨⟨hcur.vis_len, hcur.sn_len, by simp [hcur.si_len], hcur.ord_count,
              hcur.ord_live, hcur.ord_nodup, hcur.vis_iff, hcur.sp_le,
              fun k hk => hcur.frames_live k hk⟩, ?_⟩, ?_⟩
            · intro f hf
              have hcost : unvisitedCost c.toGraph (visitedFn v) +
                  stackCost (stackFrames c sn.val si.val s.val) ≤ f + 1 := by
                rw [hframes_s, hslice_cons]
                rw [hframes_si2] at hf
                simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf ⊢
                omega
              have hstep := hcur_target (f + 1) hcost
              rw [hframes_s, hslice_cons] at hstep
              have hcond_f : (c.toGraph.live w.val && !visitedFn v w.val) = false := by
                simp [c, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hw_lt, hblive_f]
              simp only [dfsLoop, hcond_f, Bool.false_eq_true, ↓reduceIte] at hstep
              rw [← hframes_si2] at hstep
              exact hstep
            · dsimp only [measure]
              simp only [alloc.vec.Vec.set_val_eq]
              have hrem := stackRemEdges_set_lt edges.val.length si.val s.val top.val i2
                (by rw [hcur.si_len]; have := hcur.sp_le; omega) (by omega)
                (by simpa [idx] using hidx_lt) (by simpa [idx] using hi2_eq)
              omega
        · simp only [hwn, ↓reduceIte]
          change ok (cont (v, o, sn, si.set top i2, s)) ⦃ _ ⦄
          rw [WP.spec_ok]
          refine ⟨⟨⟨hcur.vis_len, hcur.sn_len, by simp [hcur.si_len], hcur.ord_count,
            hcur.ord_live, hcur.ord_nodup, hcur.vis_iff, hcur.sp_le,
            fun k hk => hcur.frames_live k hk⟩, ?_⟩, ?_⟩
          · intro f hf
            have hcost : unvisitedCost c.toGraph (visitedFn v) +
                stackCost (stackFrames c sn.val si.val s.val) ≤ f + 1 := by
              rw [hframes_s, hslice_cons]
              rw [hframes_si2] at hf
              simp only [stackCost, List.map_cons, List.sum_cons, List.length_cons] at hf ⊢
              omega
            have hstep := hcur_target (f + 1) hcost
            rw [hframes_s, hslice_cons] at hstep
            have hnot_lt : ¬ w.val < live.val.length := by
              have : ¬ w.val < n.val := hwn; omega
            have hcond_f : (c.toGraph.live w.val && !visitedFn v w.val) = false := by
              simp [c, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hnot_lt]
            simp only [dfsLoop, hcond_f, Bool.false_eq_true, ↓reduceIte] at hstep
            rw [← hframes_si2] at hstep
            exact hstep
          · dsimp only [measure]
            simp only [alloc.vec.Vec.set_val_eq]
            have hrem := stackRemEdges_set_lt edges.val.length si.val s.val top.val i2
              (by rw [hcur.si_len]; have := hcur.sp_le; omega) (by omega)
              (by simpa [idx] using hidx_lt) (by simpa [idx] using hi2_eq)
            omega
      · simp only [h1, ↓reduceIte]
        change ok (cont (v, o, sn, si, top)) ⦃ _ ⦄
        rw [WP.spec_ok]
        refine ⟨⟨⟨hcur.vis_len, hcur.sn_len, hcur.si_len, hcur.ord_count,
          hcur.ord_live, hcur.ord_nodup, hcur.vis_iff,
          by have := hcur.sp_le; omega,
          fun k hk => hcur.frames_live k (by omega)⟩, ?_⟩, ?_⟩
        · intro f hf
          have hslice_nil : sliceList c.edges idx.val end_e.val = [] :=
            sliceList_empty_of_le (by have : ¬ idx.val < end_e.val := h1; omega)
          have hcost : unvisitedCost c.toGraph (visitedFn v) +
              stackCost (stackFrames c sn.val si.val s.val) ≤ f + 1 := by
            rw [hframes_s, hslice_nil]
            simp only [stackCost, List.map_cons, List.sum_cons, List.length_nil] at hf ⊢
            omega
          have hstep := hcur_target (f + 1) hcost
          rw [hframes_s, hslice_nil] at hstep
          simp only [dfsLoop] at hstep
          exact hstep
        · dsimp only [measure]
          have hpop := stackRemEdges_succ edges.val.length si.val top.val
            (by rw [hcur.si_len]; have := hcur.sp_le; omega)
          rw [htop1] at hpop
          omega
    · have hs_zero : s.val = 0 := by
        have : ¬ (0 < s.val) := hs_pos
        omega
      simp only [hs_pos, ↓reduceIte, WP.spec_ok]
      have hframes_nil : stackFrames c sn.val si.val s.val = [] := by
        simp [stackFrames, hs_zero]
      have hstep := hcur_target (unvisitedCost c.toGraph (visitedFn v)) (by
        rw [hframes_nil]; simp [stackCost])
      rw [hframes_nil] at hstep
      cases huc : unvisitedCost c.toGraph (visitedFn v) with
      | zero => simp [huc, dfsLoop] at hstep; exact hstep
      | succ k => simp [huc, dfsLoop] at hstep; exact hstep
  · exact ⟨hinv, htarget⟩

/-! ### Top-Level Theorems for Extracted Rust `dfs_csr` -/

/--
Extracted Rust `dfs_csr` terminates unconditionally without panicking on any valid slice inputs
and returns a duplicate-free list of live node indices within bounds.
-/
theorem dfs_csr_total
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize) :
    dfs_csr offsets edges live start ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ := by
  unfold dfs_csr
  let n := Slice.len live
  have hn : n.val = live.val.length := by simp [n, Slice.len]
  by_cases hstart_ge : start ≥ Slice.len live
  · simp only [hstart_ge, ↓reduceIte, WP.spec_ok]
    exact ⟨by simp, by intro x hx; simp [alloc.vec.Vec.new] at hx, by simp [alloc.vec.Vec.new]⟩
  · simp only [hstart_ge, ↓reduceIte]
    have hstart_lt : start.val < live.val.length := by
      have : ¬ start.val ≥ n.val := hstart_ge; omega
    apply WP.spec_bind (Slice.index_usize_spec live start hstart_lt)
    intro b hb
    subst hb
    by_cases hstart_live : live.val[start.val] = true
    · simp only [hstart_live, ↓reduceIte]
      by_cases hoff_short : Slice.len offsets ≤ Slice.len live
      · simp only [hoff_short, ↓reduceIte, WP.spec_ok]
        exact ⟨by simp, by intro x hx; simp [alloc.vec.Vec.new] at hx, by simp [alloc.vec.Vec.new]⟩
      · simp only [hoff_short, ↓reduceIte]
        have hoff_lt : n.val < offsets.val.length := by
          have : ¬ (Slice.len offsets).val ≤ n.val := hoff_short
          simp [Slice.len] at this
          omega
        have hclone_b : core.clone.CloneBool.clone false = ok false := rfl
        have hclone_u : core.clone.CloneUsize.clone 0#usize = ok 0#usize := rfl
        apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false n hclone_b)
        intro visited ⟨hvis_val, hvis_len⟩
        apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneUsize 0#usize n hclone_u)
        intro stackNode ⟨hsn_val, hsn_len⟩
        simp only [alloc.vec.Vec.index_mut_slice_index]
        apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec visited start (by omega))
        rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
        have hpush_len : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
          have hlive_max : live.val.length ≤ Usize.max := live.property
          simp; omega
        apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) start hpush_len)
        intro order horder_val
        have h0_val : (0#usize).val = 0 := rfl
        have h1_val : (1#usize).val = 1 := rfl
        have h0_sn : (0#usize).val < stackNode.length := by
          change 0 < stackNode.val.length
          simp [hsn_val, hn]
          omega
        apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec stackNode 0#usize h0_sn)
        rintro ⟨_, index_mut_back1⟩ ⟨_, rfl⟩
        have hstart_off : start.val < offsets.length := by
          change start.val < offsets.val.length; omega
        apply WP.spec_bind (Slice.index_usize_spec offsets start hstart_off)
        intro i1 _
        apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec stackNode 0#usize h0_sn)
        rintro ⟨_, index_mut_back2⟩ ⟨_, rfl⟩
        have hvis_start : start.val < visited.val.length := by
          simp [hvis_val, hn]; exact hstart_lt
        have hinv_init : DfsCsrInv offsets live (visited.set start true) order
            (stackNode.set 0#usize start) (stackNode.set 0#usize i1) 1#usize := by
          refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
          · simp [hvis_val, hn]
          · simp [hsn_val, hn]
          · simp [hsn_val, hn]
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
          · simp [horder_val, h1_val]
          · intro k hk
            rw [h1_val] at hk
            have hk0 : k = 0 := by omega
            subst hk0
            simp only [alloc.vec.Vec.set_val_eq, h0_val]
            rw [List.getElem_set_self]
            exact ⟨hstart_lt, by simp [hstart_lt, hstart_live]⟩
        exact dfs_csr_loop_total offsets edges live n hn hoff_lt
          (visited.set start true) order (stackNode.set 0#usize start)
          (stackNode.set 0#usize i1) 1#usize hinv_init
    · have hstart_f : live.val[start.val] = false := by
        cases h : live.val[start.val] <;> simp_all
      simp only [hstart_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
      exact ⟨by simp, by intro x hx; simp [alloc.vec.Vec.new] at hx, by simp [alloc.vec.Vec.new]⟩

/--
Exact refinement theorem: on any well-formed CSR input, extracted Rust `dfs_csr`
produces the exact same traversal list as `GraphinaVerification.dfsCsr`.
-/
theorem dfs_csr_refines_spec
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed) :
    dfs_csr offsets edges live start ⦃ res =>
      res.val.map (·.val) = dfsCsr (slicesToCsr offsets edges live) start.val ⦄ := by
  unfold dfs_csr
  let n := Slice.len live
  have hn : n.val = live.val.length := by simp [n, Slice.len]
  by_cases hstart_ge : start ≥ Slice.len live
  · simp only [hstart_ge, ↓reduceIte, WP.spec_ok]
    have hnot_lt : ¬ start.val < live.val.length := by
      have : start.val ≥ n.val := hstart_ge; omega
    have hgl : (slicesToCsr offsets edges live).toGraph.live start.val = false := by
      simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hnot_lt]
    simp [dfsCsr, dfs, hgl]
  · simp only [hstart_ge, ↓reduceIte]
    have hstart_lt : start.val < live.val.length := by
      have : ¬ start.val ≥ n.val := hstart_ge; omega
    apply WP.spec_bind (Slice.index_usize_spec live start hstart_lt)
    intro b hb
    subst hb
    by_cases hstart_live : live.val[start.val] = true
    · simp only [hstart_live, ↓reduceIte]
      have hsz : offsets.val.length = live.val.length + 1 := by
        have h1 := hc.1
        simp only [slicesToCsr] at h1
        simpa using h1
      have hoff_not_short : ¬ Slice.len offsets ≤ Slice.len live := by
        intro hle
        have hle' : offsets.val.length ≤ live.val.length := by simpa [Slice.len] using hle
        omega
      simp only [hoff_not_short, ↓reduceIte]
      have hoff_lt : n.val < offsets.val.length := by omega
      have hclone_b : core.clone.CloneBool.clone false = ok false := rfl
      have hclone_u : core.clone.CloneUsize.clone 0#usize = ok 0#usize := rfl
      apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneBool false n hclone_b)
      intro visited ⟨hvis_val, hvis_len⟩
      apply WP.spec_bind (alloc.vec.from_elem_spec core.clone.CloneUsize 0#usize n hclone_u)
      intro stackNode ⟨hsn_val, hsn_len⟩
      simp only [alloc.vec.Vec.index_mut_slice_index]
      apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec visited start (by omega))
      rintro ⟨_, index_mut_back⟩ ⟨_, rfl⟩
      have hpush_len : (alloc.vec.Vec.new Std.Usize).val.length < Usize.max := by
        have hlive_max : live.val.length ≤ Usize.max := live.property
        simp; omega
      apply WP.spec_bind (alloc.vec.Vec.push_spec (alloc.vec.Vec.new Std.Usize) start hpush_len)
      intro order horder_val
      have h0_val : (0#usize).val = 0 := rfl
      have h1_val : (1#usize).val = 1 := rfl
      have h0_sn : (0#usize).val < stackNode.length := by
        change 0 < stackNode.val.length
        simp [hsn_val, hn]
        omega
      apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec stackNode 0#usize h0_sn)
      rintro ⟨_, index_mut_back1⟩ ⟨_, rfl⟩
      have hstart_off : start.val < offsets.length := by
        change start.val < offsets.val.length; omega
      apply WP.spec_bind (Slice.index_usize_spec offsets start hstart_off)
      intro i1 hi1
      apply WP.spec_bind (alloc.vec.Vec.index_mut_usize_spec stackNode 0#usize h0_sn)
      rintro ⟨_, index_mut_back2⟩ ⟨_, rfl⟩
      have hvis_start : start.val < visited.val.length := by
        simp [hvis_val, hn]; exact hstart_lt
      have hinv_init : DfsCsrInv offsets live (visited.set start true) order
          (stackNode.set 0#usize start) (stackNode.set 0#usize i1) 1#usize := by
        refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
        · simp [hvis_val, hn]
        · simp [hsn_val, hn]
        · simp [hsn_val, hn]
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
        · simp [horder_val, h1_val]
        · intro k hk
          rw [h1_val] at hk
          have hk0 : k = 0 := by omega
          subst hk0
          simp only [alloc.vec.Vec.set_val_eq, h0_val]
          rw [List.getElem_set_self]
          exact ⟨hstart_lt, by simp [hstart_lt, hstart_live]⟩
      let c := slicesToCsr offsets edges live
      have hwf : c.toGraph.WellFormed := CsrGraph.toGraph_wellFormed hc
      have hgl : c.toGraph.live start.val = true := by
        simp [c, CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hstart_lt, hstart_live]
      have hvis_fn : visitedFn (visited.set start true) = fun x => x == start.val := by
        funext x
        rw [visitedFn_set_eq hvis_start]
        by_cases hx : x = start.val
        · subst hx; simp
        · simp [hx, visitedFn, hvis_val]
      have hframes_init :
          stackFrames c (stackNode.set 0#usize start).val (stackNode.set 0#usize i1).val (1#usize).val =
            [(start.val, c.toGraph.neighbors start.val)] := by
        have h1 : (1#usize).val = 0 + 1 := rfl
        rw [h1, stackFrames_succ]
        have hsn_0 : (((stackNode.set 0#usize start).val[0]!).val) = start.val := by
          simp only [alloc.vec.Vec.set_val_eq, h0_val]
          have h0_lt : 0 < stackNode.val.length := h0_sn
          rw [getElem!_pos (stackNode.val.set 0 start) 0 (by simpa using h0_lt)]
          simp
        have hsi_0 : (((stackNode.set 0#usize i1).val[0]!).val) = i1.val := by
          simp only [alloc.vec.Vec.set_val_eq, h0_val]
          have h0_lt : 0 < stackNode.val.length := h0_sn
          rw [getElem!_pos (stackNode.val.set 0 i1) 0 (by simpa using h0_lt)]
          simp
        have hc_off_1 : c.offsets[start.val + 1]! = min offsets.val[start.val + 1].val edges.val.length := by
          have hc_sz : start.val + 1 < c.offsets.size := by simp [c, slicesToCsr]; omega
          have hc_le := hc.2.2.1 (start.val + 1) hc_sz
          rw [getElem!_pos c.offsets (start.val + 1) hc_sz] at hc_le ⊢
          have hc_le' : offsets.val[start.val + 1].val ≤ edges.val.length := by
            simpa [c, slicesToCsr] using hc_le
          simp [c, slicesToCsr, Nat.min_eq_left hc_le']
        have hnbrs_start : sliceList c.edges i1.val (c.offsets[start.val + 1]!) = c.toGraph.neighbors start.val := by
          rw [hc_off_1]
          have hi1_eq : i1.val = offsets.val[start.val].val := by simp [hi1]
          rw [hi1_eq]
          apply sliceList_to_graph_neighbors (by omega)
          have hc_sz : start.val + 1 < c.offsets.size := by simp [c, slicesToCsr]; omega
          have hc_le := hc.2.2.1 (start.val + 1) hc_sz
          rw [getElem!_pos c.offsets (start.val + 1) hc_sz] at hc_le
          simpa [c, slicesToCsr] using hc_le
        rw [hsn_0, hsi_0, hnbrs_start]
        simp [stackFrames]
      have hord_init : order.val.map (·.val) = [start.val] := by
        simp [horder_val, alloc.vec.Vec.new]
      apply dfs_csr_loop_refines offsets edges live n hn hoff_lt hc
        (visited.set start true) order (stackNode.set 0#usize start)
        (stackNode.set 0#usize i1) 1#usize hinv_init (dfsCsr c start.val)
      intro f hf
      rw [hvis_fn, hframes_init] at hf ⊢
      rw [hord_init]
      simp only [dfsCsr, dfs, hgl, ↓reduceIte]
      exact dfsLoop_fuel_irrel hwf f (dfsFuel c.toGraph)
        (fun x => x == start.val) [(start.val, c.toGraph.neighbors start.val)] [start.val]
        hf (dfs_fuel_init hwf hgl)
    · have hstart_f : live.val[start.val] = false := by
        cases h : live.val[start.val] <;> simp_all
      simp only [hstart_f, Bool.false_eq_true, ↓reduceIte, WP.spec_ok]
      have hgl : (slicesToCsr offsets edges live).toGraph.live start.val = false := by
        simp [CsrGraph.toGraph, CsrGraph.liveFn, slicesToCsr, hstart_lt, hstart_f]
      simp [dfsCsr, dfs, hgl]

/-! ### End-to-End Correctness Corollaries on Extracted Rust `dfs_csr` -/

theorem dfs_csr_missing_start
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hmissing : (slicesToCsr offsets edges live).toGraph.live start.val = false) :
    dfs_csr offsets edges live start ⦃ res => res.val = [] ⦄ := by
  apply WP.spec_mono (dfs_csr_refines_spec offsets edges live start hc)
  intro res hres
  have hspec := dfs_missing_start hmissing
  change dfsCsr (slicesToCsr offsets edges live) start.val = [] at hspec
  rw [hspec] at hres
  exact List.map_eq_nil_iff.mp hres

theorem dfs_csr_head
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    dfs_csr offsets edges live start ⦃ res => (res.val.map (·.val)).head? = some start.val ⦄ := by
  apply WP.spec_mono (dfs_csr_refines_spec offsets edges live start hc)
  intro res hres
  rw [hres]
  exact dfs_head (CsrGraph.toGraph_wellFormed hc) hstart

theorem dfs_csr_mem_iff_reachable
    (offsets edges : Slice Std.Usize) (live : Slice Bool) (start : Std.Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    dfs_csr offsets edges live start ⦃ res =>
      ∀ v, v ∈ res.val.map (·.val) ↔ (slicesToCsr offsets edges live).toGraph.Reachable start.val v ⦄ := by
  apply WP.spec_mono (dfs_csr_refines_spec offsets edges live start hc)
  intro res hres
  rw [hres]
  exact dfsCsr_mem_iff_reachable hc hstart

end GraphinaVerification

end
