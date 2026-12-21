## Verification Roadmap

### Overview

This roadmap tracks the plan to provide machine-checked correctness proofs for core Graphina algorithms in Lean 4.
Work progresses through four verification tiers so each step delivers concrete checks before full Rust refinement is complete.

| Tier | Description |
| --- | --- |
| Tier 1 | Executable Lean 4 specification and proofs over a Graphina graph model |
| Tier 2 | Lean differential oracle exported to JSON and replayed against Rust tests |
| Tier 3 | Direct Rust-to-Lean extraction of slice kernels via Charon and Aeneas |
| Tier 4 | Machine-checked refinement proof linking extracted Rust code to the Lean specification |

### Phase 1 Foundation and Traversal Baseline (Completed)

- [x] Lean `Graph` and `CsrGraph` model with node bounds, live flags, ordered adjacency, and mathlib `SimpleGraph` bridge in [Graph.lean](GraphinaVerification/Graph.lean)
- [x] Proved `bfs` and `bfsCsr` specifications in [Bfs.lean](GraphinaVerification/Bfs.lean) covering termination, no duplicate visits, live-node closure, exact reachability, and nondecreasing distance
- [x] Proved `connectedComponents` specification in [ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean) covering nonemptiness, no duplicates, pairwise disjointness, live-node coverage, and reachability equivalence
- [x] Executable Lean differential oracle in [ExportOracle.lean](ExportOracle.lean), [lean_traversal_oracle.json](../tests/oracle/lean_traversal_oracle.json), and [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs)
- [x] Direct Charon and Aeneas extraction of `bfs_csr` into [BfsCsr.lean](extraction/generated/BfsCsr.lean)
- [x] Minimal standalone blocker reproducers in [repro_arrow_iterator.rs](extraction/repro/repro_arrow_iterator.rs) and [repro_vecdeque_opaque.rs](extraction/repro/repro_vecdeque_opaque.rs)
- [x] Continuous integration drift checks via `make verify`, `make verify-oracle-check`, and `make verify-extraction`

### Phase 2 First End-to-End Rust Refinement Proof (Completed)

- [x] Alignment of [lean-toolchain](lean-toolchain) and Nix shells on Aeneas's Lean backend (`v4.36.0-rc2`)
- [x] Lake integration of the Aeneas Lean standard library so [BfsCsr.lean](extraction/generated/BfsCsr.lean) compiles inside `GraphinaVerification`
- [x] Termination and panic-freedom proof (`bfs_csr_total`) for the extracted `traversal.algorithms.bfs_csr` definition in [BfsCsrProof.lean](GraphinaVerification/BfsCsrProof.lean)
- [x] Machine-checked refinement proof (`bfs_csr_refines_spec`) showing extracted `bfs_csr` produces the same output as `GraphinaVerification.bfsCsr` on well-formed CSR inputs

### Phase 3 Core Graph Algorithms and Slice Kernels (In Progress)

- [x] Traversal specification in [Dfs.lean](GraphinaVerification/Dfs.lean), differential oracle cases, CSR extraction into [DfsCsr.lean](extraction/generated/DfsCsr.lean), and Tier 4 refinement proofs in [DfsCsrProof.lean](GraphinaVerification/DfsCsrProof.lean) for `dfs` and `dfs_csr`
- [x] Connectivity CSR extraction into [ConnectedComponentsCsr.lean](extraction/generated/ConnectedComponentsCsr.lean) and Tier 4 refinement proofs in [ConnectedComponentsCsrProof.lean](GraphinaVerification/ConnectedComponentsCsrProof.lean) for `connected_components_csr`
- [x] Traversal specification in [Bidis.lean](GraphinaVerification/Bidis.lean), differential oracle cases, CSR extraction into [BidisCsr.lean](extraction/generated/BidisCsr.lean), and Tier 4 refinement proofs in [BidisCsrProof.lean](GraphinaVerification/BidisCsrProof.lean) for unweighted shortest-path `bidis` and `bidis_csr`
- [x] Connectivity specification in [WeaklyConnectedComponents.lean](GraphinaVerification/WeaklyConnectedComponents.lean), differential oracle cases, CSR extraction into [WeaklyConnectedComponentsCsr.lean](extraction/generated/WeaklyConnectedComponentsCsr.lean), and Tier 4 refinement proofs in [WeaklyConnectedComponentsCsrProof.lean](GraphinaVerification/WeaklyConnectedComponentsCsrProof.lean) for `weakly_connected_components` and `weakly_connected_components_csr`
- [x] Connectivity specification in [StronglyConnectedComponents.lean](GraphinaVerification/StronglyConnectedComponents.lean), differential oracle cases, CSR extraction into [StronglyConnectedComponentsCsr.lean](extraction/generated/StronglyConnectedComponentsCsr.lean), and Tier 4 refinement proofs in [StronglyConnectedComponentsCsrProof.lean](GraphinaVerification/StronglyConnectedComponentsCsrProof.lean) for `strongly_connected_components` and `strongly_connected_components_csr`
- [ ] Weighted graph model (`WeightedGraph` and `WeightedCsrGraph`) with non-negative and signed weight predicates
- [ ] Shortest-path specifications, differential oracle cases, and CSR kernels for `dijkstra` (non-negative weight optimality and negative-weight rejection) and `bellman_ford` (negative-cycle detection and shortest-path optimality)
- [ ] Minimum spanning tree specifications, differential oracle cases, and slice kernels for `kruskal_mst` (including union-find forest invariants) and `prim_mst`

### Phase 4 Rust Adapter Verification and Bounded Model Checking

- [ ] Bounded model checking with Kani for panic-freedom and index bounds safety on `BaseGraph` adapters and `petgraph` wrappers
- [ ] Upstream tracking of the Aeneas iterator arrow-type error and `VecDeque` standard library support
- [ ] Direct extraction evaluation for `BaseGraph` methods as Charon and Aeneas support matures

### Phase 5 Higher-Level Extensions and Long-Term Scope

- [ ] Discrete structural specifications for `core::validation` checks and `subgraphs` node-remapping invariants
- [ ] Discrete metric specifications for node degrees, triangle counts, and transitivity
- [ ] Structural invariant specifications for approximation algorithms (such as matching validity and vertex cover bounds)

#### Out of Scope for Now

Floating-point iterative, randomized, and spectral algorithms (such as `pagerank`, `louvain`, `infomap`, and `spectral_clustering`) and Rayon parallel schedulers remain verified through NetworkX oracle corpora, property-based tests, and cross-algorithm regression tests rather than Lean proofs.

### Verification Criteria

Every algorithm added to `verification/` must satisfy the following rules.

- Zero `sorry` axioms and zero compiler warnings under `make verify`
- Explicit documentation of Rust source paths, graph assumptions, and proof boundaries in [verification/README.md](README.md)
- Lean differential oracle replay tests under `tests/` for every executable specification
- Automated drift checks in [.github/workflows/verification.yml](../.github/workflows/verification.yml) for any extracted Lean file
