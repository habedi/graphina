module

import GraphinaVerification
import Aeneas

open GraphinaVerification

-- Keep the mathlib SimpleGraph vocabulary checks.
example {V : Type} (g : SimpleGraph V) (v : V) : g.Reachable v v :=
  SimpleGraph.Reachable.refl v

example {V : Type} (g : SimpleGraph V) (u v w : V)
    (huv : g.Reachable u v) (hvw : g.Reachable v w) : g.Reachable u w :=
  huv.trans hvw

-- Executable checks of the proved Graphina BFS and ConnectedComponents specs.

private def emptyCsr : CsrGraph :=
  { offsets := #[0], edges := #[], live := #[] }

example : bfsCsr emptyCsr 0 = [] := by decide
example : dfsCsr emptyCsr 0 = [] := by decide

private def sparseDirectedCsr : CsrGraph :=
  -- Node 1 is removed (live = false); edges: 0 -> [2, 3], 2 -> [3], 3 -> [0] (cycle + shortcut).
  { offsets := #[0, 2, 2, 3, 4]
    edges := #[2, 3, 3, 0]
    live := #[true, false, true, true] }

example : bfsCsr sparseDirectedCsr 1 = [] := by decide

private def directedChainCsr : CsrGraph :=
  -- Directed chain 0 -> 1 -> 2 -> 3, plus removed node 4.
  { offsets := #[0, 1, 2, 3, 3, 3]
    edges := #[1, 2, 3]
    live := #[true, true, true, true, false] }

private def directedChainRevCsr : CsrGraph :=
  { offsets := #[0, 0, 1, 2, 3, 3]
    edges := #[0, 1, 2]
    live := #[true, true, true, true, false] }

example : weaklyConnectedComponentsCsr directedChainCsr directedChainRevCsr = [[0, 1, 2, 3]] := by decide
example : stronglyConnectedComponentsCsr emptyCsr emptyCsr = [] := by decide
example : stronglyConnectedComponentsCsr directedChainCsr directedChainRevCsr = [[0], [1], [2], [3]] := by decide
example : bidisCsr directedChainCsr directedChainRevCsr 0 0 = some [0] := by decide
example : bidisCsr directedChainCsr directedChainRevCsr 0 2 = some [0, 1, 2] := by decide
example : bidisCsr directedChainCsr directedChainRevCsr 0 3 = some [0, 1, 2, 3] := by decide
example : bidisCsr directedChainCsr directedChainRevCsr 3 0 = none := by decide
example : bidisCsr directedChainCsr directedChainRevCsr 0 4 = none := by decide
example : bfsCsr sparseDirectedCsr 5 = [] := by decide
example : bfsCsr sparseDirectedCsr 0 = [0, 2, 3] := by decide
example : dfsCsr sparseDirectedCsr 1 = [] := by decide
example : dfsCsr sparseDirectedCsr 5 = [] := by decide
example : dfsCsr sparseDirectedCsr 0 = [0, 2, 3] := by decide

private def selfLoopParallelCsr : CsrGraph :=
  -- Self-loops and parallel edges: 0 -> [0, 1, 1], 1 -> [0, 1, 2], 2 -> [1].
  { offsets := #[0, 3, 6, 7]
    edges := #[0, 1, 1, 0, 1, 2, 1]
    live := #[true, true, true] }

example : bfsCsr selfLoopParallelCsr 0 = [0, 1, 2] := by decide
example : dfsCsr selfLoopParallelCsr 0 = [0, 1, 2] := by decide
example : connectedComponents selfLoopParallelCsr.toGraph = [[0, 1, 2]] := by decide

private def disconnectedCsr : CsrGraph :=
  -- Two components {0, 2} and {3, 4}, with removed node 1.
  { offsets := #[0, 1, 1, 2, 3, 4]
    edges := #[2, 0, 4, 3]
    live := #[true, false, true, true, true] }

example : bfsCsr disconnectedCsr 0 = [0, 2] := by decide
example : bfsCsr disconnectedCsr 3 = [3, 4] := by decide
example : dfsCsr disconnectedCsr 0 = [0, 2] := by decide
example : dfsCsr disconnectedCsr 3 = [3, 4] := by decide
example : connectedComponents disconnectedCsr.toGraph = [[0, 2], [3, 4]] := by decide

private def layeredDiamondCsr : CsrGraph :=
  -- Diamond + tail: 0 -> [1, 2], 1 -> [3], 2 -> [3, 4], 3 -> [4], 4 -> [].
  { offsets := #[0, 2, 3, 5, 6, 6]
    edges := #[1, 2, 3, 3, 4, 4]
    live := #[true, true, true, true, true] }

example : bfsCsr layeredDiamondCsr 0 = [0, 1, 2, 3, 4] := by decide
example : dfsCsr layeredDiamondCsr 0 = [0, 1, 3, 4, 2] := by decide

-- Compile-time checks instantiating the extracted Rust `bfs_csr` proofs.
section ExtractedRustProofs

open Aeneas Aeneas.Std

example (offsets edges : Slice Usize) (live : Slice Bool) (start : Usize) :
    GraphinaBfsCsr.traversal.algorithms.bfs_csr offsets edges live start ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ :=
  bfs_csr_total offsets edges live start

example (offsets edges : Slice Usize) (live : Slice Bool) (start : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed) :
    GraphinaBfsCsr.traversal.algorithms.bfs_csr offsets edges live start ⦃ res =>
      res.val.map (·.val) = bfsCsr (slicesToCsr offsets edges live) start.val ⦄ :=
  bfs_csr_refines_spec offsets edges live start hc

example (offsets edges : Slice Usize) (live : Slice Bool) (start : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    GraphinaBfsCsr.traversal.algorithms.bfs_csr offsets edges live start ⦃ res =>
      ∀ v, v ∈ res.val.map (·.val) ↔ (slicesToCsr offsets edges live).toGraph.Reachable start.val v ⦄ :=
  bfs_csr_mem_iff_reachable offsets edges live start hc hstart

example (offsets edges : Slice Usize) (live : Slice Bool) (start : Usize) :
    GraphinaDfsCsr.traversal.algorithms.dfs_csr offsets edges live start ⦃ res =>
      res.val.length ≤ live.val.length ∧
      (∀ x ∈ res.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      res.val.Nodup ⦄ :=
  dfs_csr_total offsets edges live start

example (offsets edges : Slice Usize) (live : Slice Bool) (start : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed) :
    GraphinaDfsCsr.traversal.algorithms.dfs_csr offsets edges live start ⦃ res =>
      res.val.map (·.val) = dfsCsr (slicesToCsr offsets edges live) start.val ⦄ :=
  dfs_csr_refines_spec offsets edges live start hc

example (offsets edges : Slice Usize) (live : Slice Bool) (start : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hstart : (slicesToCsr offsets edges live).toGraph.live start.val = true) :
    GraphinaDfsCsr.traversal.algorithms.dfs_csr offsets edges live start ⦃ res =>
      ∀ v, v ∈ res.val.map (·.val) ↔ (slicesToCsr offsets edges live).toGraph.Reachable start.val v ⦄ :=
  dfs_csr_mem_iff_reachable offsets edges live start hc hstart

example (offsets edges : Slice Usize) (live : Slice Bool) :
    GraphinaConnectedComponentsCsr.community.connected_components.connected_components_csr
        offsets edges live ⦃ res =>
      (∀ c ∈ res.val, c.val ≠ []) ∧
      (∀ c ∈ res.val, ∀ x ∈ c.val, x.val < live.val.length ∧ live.val[x.val]! = true) ∧
      (∀ c ∈ res.val, c.val.Nodup) ∧
      res.val.Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁.val → x ∉ c₂.val) ⦄ :=
  connected_components_csr_total offsets edges live

example (offsets edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hsym : (slicesToCsr offsets edges live).toGraph.Symmetric) :
    GraphinaConnectedComponentsCsr.community.connected_components.connected_components_csr
        offsets edges live ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        connectedComponents (slicesToCsr offsets edges live).toGraph ⦄ :=
  connected_components_csr_refines_spec offsets edges live hc hsym

example (offsets edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hsym : (slicesToCsr offsets edges live).toGraph.Symmetric) :
    GraphinaConnectedComponentsCsr.community.connected_components.connected_components_csr
        offsets edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), ∀ u ∈ c, ∀ v,
        v ∈ c ↔ (slicesToCsr offsets edges live).toGraph.Reachable u v ⦄ :=
  connected_components_csr_same_iff_reachable offsets edges live hc hsym

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool) :
    GraphinaWeaklyConnectedComponentsCsr.community.connected_components.weakly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ _ => True ⦄ :=
  WP.spec_mono (wcc_csr_total offsets edges rev_offsets rev_edges live) (fun _ _ => trivial)

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    GraphinaWeaklyConnectedComponentsCsr.community.connected_components.weakly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        weaklyConnectedComponentsCsr (slicesToCsr offsets edges live)
          (slicesToCsr rev_offsets rev_edges live) ⦄ :=
  wcc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev ht

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    GraphinaWeaklyConnectedComponentsCsr.community.connected_components.weakly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), ∀ u ∈ c, ∀ v,
        v ∈ c ↔
          ((slicesToCsr offsets edges live).toGraph.symmetrize
            (slicesToCsr rev_offsets rev_edges live).toGraph).Reachable u v ⦄ :=
  wcc_csr_same_iff_weakly_reachable offsets edges rev_offsets rev_edges live hc hcRev ht

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (start target : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    GraphinaBidisCsr.traversal.algorithms.bidis_csr
        offsets edges rev_offsets rev_edges live start target ⦃ _ => True ⦄ :=
  bidis_csr_total offsets edges rev_offsets rev_edges live start target hc hcRev

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (start target : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    GraphinaBidisCsr.traversal.algorithms.bidis_csr
        offsets edges rev_offsets rev_edges live start target ⦃ res =>
      res.map (fun v => v.val.map (·.val)) =
        bidisCsr (slicesToCsr offsets edges live) (slicesToCsr rev_offsets rev_edges live)
          start.val target.val ⦄ :=
  bidis_csr_refines_spec offsets edges rev_offsets rev_edges live start target hc hcRev

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (start target : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    GraphinaBidisCsr.traversal.algorithms.bidis_csr
        offsets edges rev_offsets rev_edges live start target ⦃ res =>
      ∀ path, res = some path →
        (slicesToCsr offsets edges live).toGraph.MinDist start.val target.val (path.val.length - 1) ⦄ :=
  bidis_csr_some_shortest offsets edges rev_offsets rev_edges live start target hc hcRev ht

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (start target : Usize)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    GraphinaBidisCsr.traversal.algorithms.bidis_csr
        offsets edges rev_offsets rev_edges live start target ⦃ res =>
      res.isSome ↔ (slicesToCsr offsets edges live).toGraph.Reachable start.val target.val ⦄ :=
  bidis_csr_isSome_iff_reachable offsets edges rev_offsets rev_edges live start target hc hcRev ht

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool) :
    GraphinaStronglyConnectedComponentsCsr.community.connected_components.strongly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ _ => True ⦄ :=
  WP.spec_mono (scc_csr_total offsets edges rev_offsets rev_edges live) (fun _ _ => trivial)

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed) :
    GraphinaStronglyConnectedComponentsCsr.community.connected_components.strongly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ res =>
      res.val.map (fun c => c.val.map (·.val)) =
        stronglyConnectedComponentsCsr (slicesToCsr offsets edges live)
          (slicesToCsr rev_offsets rev_edges live) ⦄ :=
  scc_csr_refines_spec offsets edges rev_offsets rev_edges live hc hcRev

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    GraphinaStronglyConnectedComponentsCsr.community.connected_components.strongly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ res =>
      ∀ c ∈ res.val.map (fun c => c.val.map (·.val)), ∀ u ∈ c, ∀ v,
        v ∈ c ↔
          (slicesToCsr offsets edges live).toGraph.Reachable u v ∧
          (slicesToCsr offsets edges live).toGraph.Reachable v u ⦄ :=
  scc_csr_same_iff_mutually_reachable offsets edges rev_offsets rev_edges live hc hcRev ht

example (offsets edges rev_offsets rev_edges : Slice Usize) (live : Slice Bool)
    (hc : (slicesToCsr offsets edges live).WellFormed)
    (hcRev : (slicesToCsr rev_offsets rev_edges live).WellFormed)
    (ht : (slicesToCsr offsets edges live).toGraph.IsTranspose
      (slicesToCsr rev_offsets rev_edges live).toGraph) :
    GraphinaStronglyConnectedComponentsCsr.community.connected_components.strongly_connected_components_csr
        offsets edges rev_offsets rev_edges live ⦃ res =>
      (res.val.map (fun c => c.val.map (·.val))).Pairwise
        (fun c₁ c₂ => ∀ u ∈ c₁, ∀ v ∈ c₂,
          ¬ (slicesToCsr offsets edges live).toGraph.Reachable v u) ⦄ :=
  scc_csr_topological offsets edges rev_offsets rev_edges live hc hcRev ht

end ExtractedRustProofs
