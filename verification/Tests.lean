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

private def sparseDirectedCsr : CsrGraph :=
  -- Node 1 is removed (live = false); edges: 0 -> [2, 3], 2 -> [3], 3 -> [0] (cycle + shortcut).
  { offsets := #[0, 2, 2, 3, 4]
    edges := #[2, 3, 3, 0]
    live := #[true, false, true, true] }

example : bfsCsr sparseDirectedCsr 1 = [] := by decide
example : bfsCsr sparseDirectedCsr 5 = [] := by decide
example : bfsCsr sparseDirectedCsr 0 = [0, 2, 3] := by decide

private def selfLoopParallelCsr : CsrGraph :=
  -- Self-loops and parallel edges: 0 -> [0, 1, 1], 1 -> [0, 1, 2], 2 -> [1].
  { offsets := #[0, 3, 6, 7]
    edges := #[0, 1, 1, 0, 1, 2, 1]
    live := #[true, true, true] }

example : bfsCsr selfLoopParallelCsr 0 = [0, 1, 2] := by decide
example : connectedComponents selfLoopParallelCsr.toGraph = [[0, 1, 2]] := by decide

private def disconnectedCsr : CsrGraph :=
  -- Two components {0, 2} and {3, 4}, with removed node 1.
  { offsets := #[0, 1, 1, 2, 3, 4]
    edges := #[2, 0, 4, 3]
    live := #[true, false, true, true, true] }

example : bfsCsr disconnectedCsr 0 = [0, 2] := by decide
example : bfsCsr disconnectedCsr 3 = [3, 4] := by decide
example : connectedComponents disconnectedCsr.toGraph = [[0, 2], [3, 4]] := by decide

private def layeredDiamondCsr : CsrGraph :=
  -- Diamond + tail: 0 -> [1, 2], 1 -> [3], 2 -> [3, 4], 3 -> [4], 4 -> [].
  { offsets := #[0, 2, 3, 5, 6, 6]
    edges := #[1, 2, 3, 3, 4, 4]
    live := #[true, true, true, true, true] }

example : bfsCsr layeredDiamondCsr 0 = [0, 1, 2, 3, 4] := by decide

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

end ExtractedRustProofs
