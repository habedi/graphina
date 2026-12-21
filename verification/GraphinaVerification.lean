module

public import Mathlib.Combinatorics.SimpleGraph.Connectivity.Connected
public import GraphinaVerification.Graph
public import GraphinaVerification.Bfs
public import GraphinaVerification.Dfs
public import GraphinaVerification.ConnectedComponents
public import GraphinaVerification.WeaklyConnectedComponents
public import GraphinaVerification.StronglyConnectedComponents
public import GraphinaVerification.Bidis
public import GraphinaVerification.BfsCsrProof
public import GraphinaVerification.DfsCsrProof
public import GraphinaVerification.ConnectedComponentsCsrProof
public import GraphinaVerification.WeaklyConnectedComponentsCsrProof
public import GraphinaVerification.StronglyConnectedComponentsCsrProof
public import GraphinaVerification.BidisCsrProof

/-!
# Graphina Verification

This library defines a Lean 4 model of Graphina's `BaseGraph` and `CsrGraph`
structures along with executable specifications and correctness proofs for
`bfs`, `bfsCsr`, `dfs`, `dfsCsr`, `connectedComponents`,
`weaklyConnectedComponents`, `stronglyConnectedComponents`, and `bidis`, as
well as total correctness and refinement proofs for the extracted Rust CSR
kernels.
-/
