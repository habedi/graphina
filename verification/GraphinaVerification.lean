module

public import Mathlib.Combinatorics.SimpleGraph.Connectivity.Connected
public import GraphinaVerification.Graph
public import GraphinaVerification.Bfs
public import GraphinaVerification.ConnectedComponents
public import GraphinaVerification.BfsCsrProof

/-!
# Graphina Verification

This library defines a Lean 4 model of Graphina's `BaseGraph` and `CsrGraph`
structures along with executable specifications and correctness proofs for
`bfs`, `bfsCsr`, and `connectedComponents`.
-/
