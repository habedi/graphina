## Graphina Verification

> [!WARNING]
> Verifying Graphina's algorithms is in an early stage.
> The CSR kernels `bfs_csr`, `dfs_csr`, `bidis_csr`, `connected_components_csr`, `weakly_connected_components_csr`, and `strongly_connected_components_csr` have Tier 4 refinement proofs, while `BaseGraph` adapters and remaining algorithms remain future work.

This directory is a separate Lean 4 project within the Graphina repository.
It reuses the Lake library, test driver, and pinned Lean and mathlib versions
from [template-lean-project](https://github.com/habedi/template-lean-project).
The dependency manifest pins the transitive dependencies as well.
See [ROADMAP.md](ROADMAP.md) for the phased verification plan.

### Algorithm Verification Status

| Algorithm | Tier | Lean Module | Rust Source | Proof Boundaries and Assumptions |
| --- | --- | --- | --- | --- |
| `bfs` | Model proved + Lean differential oracle | [Bfs.lean](GraphinaVerification/Bfs.lean) | [algorithms.rs](../src/traversal/algorithms.rs) | Proves termination, no duplicate visits, live-node closure, exact reachability, and nondecreasing distance on `Graph`; Rust `BaseGraph::bfs` is tested against the Lean oracle in [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs). |
| `bfs_csr` | Tier 4 (Refinement proved) | [Bfs.lean](GraphinaVerification/Bfs.lean), [BfsCsr.lean](extraction/generated/BfsCsr.lean), [BfsCsrProof.lean](GraphinaVerification/BfsCsrProof.lean) | [algorithms.rs](../src/traversal/algorithms.rs) | Slice-based CSR kernel extracts cleanly via Charon and Aeneas (`make verify-extraction`); `BfsCsrProof.lean` proves unconditional termination and panic-freedom (`bfs_csr_total`), exact refinement against `bfsCsr` (`bfs_csr_refines_spec`), and reachability and distance monotonicity corollaries directly on the extracted Rust function. |
| `dfs` | Model proved + Lean differential oracle | [Dfs.lean](GraphinaVerification/Dfs.lean) | [algorithms.rs](../src/traversal/algorithms.rs) | Proves termination, no duplicate visits, live-node closure, and exact reachability on `Graph`; Rust `BaseGraph::dfs` is tested against the Lean oracle in [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs). |
| `dfs_csr` | Tier 4 (Refinement proved) | [Dfs.lean](GraphinaVerification/Dfs.lean), [DfsCsr.lean](extraction/generated/DfsCsr.lean), [DfsCsrProof.lean](GraphinaVerification/DfsCsrProof.lean) | [algorithms.rs](../src/traversal/algorithms.rs) | Slice-based CSR kernel uses pre-allocated stack arrays with an explicit stack pointer; `DfsCsrProof.lean` proves unconditional termination and panic-freedom (`dfs_csr_total`), exact refinement against `dfsCsr` (`dfs_csr_refines_spec`), and reachability corollaries directly on the extracted Rust function. |
| `bidis` | Model proved + Lean differential oracle | [Bidis.lean](GraphinaVerification/Bidis.lean) | [algorithms.rs](../src/traversal/algorithms.rs) | Proves termination, valid directed path construction, unweighted shortest-path optimality (`MinDist`), and reachability equivalence on `Graph`; Rust `bidis` is tested against the Lean oracle in [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs). |
| `bidis_csr` | Tier 4 (Refinement proved) | [Bidis.lean](GraphinaVerification/Bidis.lean), [BidisCsr.lean](extraction/generated/BidisCsr.lean), [BidisCsrProof.lean](GraphinaVerification/BidisCsrProof.lean) | [algorithms.rs](../src/traversal/algorithms.rs) | Slice-based bidirectional CSR kernel searches forward and reverse CSR arrays without `VecDeque` or `MaybeUninit`; `BidisCsrProof.lean` proves unconditional termination (`bidis_csr_total`), exact refinement against `bidisCsr` (`bidis_csr_refines_spec`), and shortest-path and reachability corollaries directly on the extracted Rust function. |
| `connected_components` | Model proved + Lean differential oracle | [ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean) | [connected_components.rs](../src/community/connected_components.rs) | Proves nonemptiness, no duplicates, pairwise disjointness, live-node coverage, and reachability equivalence for `Graph.WellFormed` and `Graph.Symmetric`; Rust `connected_components` is tested against the Lean oracle in `oracle_lean_tests.rs`. |
| `connected_components_csr` | Tier 4 (Refinement proved) | [ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean), [ConnectedComponentsCsr.lean](extraction/generated/ConnectedComponentsCsr.lean), [ConnectedComponentsCsrProof.lean](GraphinaVerification/ConnectedComponentsCsrProof.lean) | [connected_components.rs](../src/community/connected_components.rs) | Slice-based CSR kernel reuses a shared visited vector across components; `ConnectedComponentsCsrProof.lean` proves unconditional termination (`connected_components_csr_total`), exact refinement against `connectedComponents` (`connected_components_csr_refines_spec`), and component partition corollaries directly on the extracted Rust function. |
| `weakly_connected_components` | Model proved + Lean differential oracle | [WeaklyConnectedComponents.lean](GraphinaVerification/WeaklyConnectedComponents.lean) | [connected_components.rs](../src/community/connected_components.rs) | Proves nonemptiness, no duplicates, pairwise disjointness, live-node coverage, and weak-reachability equivalence on symmetrized directed graphs; Rust `weakly_connected_components` is tested against the Lean oracle in `oracle_lean_tests.rs`. |
| `weakly_connected_components_csr` | Tier 4 (Refinement proved) | [WeaklyConnectedComponents.lean](GraphinaVerification/WeaklyConnectedComponents.lean), [WeaklyConnectedComponentsCsr.lean](extraction/generated/WeaklyConnectedComponentsCsr.lean), [WeaklyConnectedComponentsCsrProof.lean](GraphinaVerification/WeaklyConnectedComponentsCsrProof.lean) | [connected_components.rs](../src/community/connected_components.rs) | Slice-based CSR kernel traverses forward and transpose CSR arrays over a shared visited vector; `WeaklyConnectedComponentsCsrProof.lean` proves unconditional termination (`wcc_csr_total`), exact refinement against `weaklyConnectedComponentsCsr` (`wcc_csr_refines_spec`), and weak-component partition corollaries directly on the extracted Rust function. |
| `strongly_connected_components` | Model proved + Lean differential oracle | [StronglyConnectedComponents.lean](GraphinaVerification/StronglyConnectedComponents.lean) | [connected_components.rs](../src/community/connected_components.rs) | Proves nonemptiness, no duplicates, pairwise disjointness, live-node coverage, mutual-reachability equivalence, and reverse topological order on `Graph.WellFormed`; Rust `strongly_connected_components` is tested against the Lean oracle in `oracle_lean_tests.rs`. |
| `strongly_connected_components_csr` | Tier 4 (Refinement proved) | [StronglyConnectedComponents.lean](GraphinaVerification/StronglyConnectedComponents.lean), [StronglyConnectedComponentsCsr.lean](extraction/generated/StronglyConnectedComponentsCsr.lean), [StronglyConnectedComponentsCsrProof.lean](GraphinaVerification/StronglyConnectedComponentsCsrProof.lean) | [connected_components.rs](../src/community/connected_components.rs) | Slice-based Kosaraju CSR kernel runs iterative post-order DFS on the forward CSR graph and reverse BFS collection on the transpose CSR graph; `StronglyConnectedComponentsCsrProof.lean` proves unconditional termination (`scc_csr_total`), exact refinement against `stronglyConnectedComponentsCsr` (`scc_csr_refines_spec`), and SCC partition and topological order corollaries directly on the extracted Rust function. |
| `BaseGraph::neighbors` | Extraction blocked (reproduced) | None | [types.rs](../src/core/types.rs) | Uses `impl Iterator<Item = NodeId> + '_` with `.map(NodeId::new)`, which triggers an unsupported arrow-type error in Aeneas; reproduced in [repro_arrow_iterator.rs](extraction/repro/repro_arrow_iterator.rs). |

### Current Scope

- **Graph model** ([Graph.lean](GraphinaVerification/Graph.lean)): Models Graphina's `BaseGraph` invariants (`nodeBound`, `live`, and ordered `neighbors` supporting directed graphs, undirected graphs, self-loops, parallel edges, and removed nodes), `CsrGraph` well-formedness, `ReachableIn`, `Reachable`, `MinDist`, and an equivalence bridge (`toSimpleGraph_reachable_iff`) to mathlib's `SimpleGraph`.
- **BFS specification and proofs** ([Bfs.lean](GraphinaVerification/Bfs.lean)): Defines executable `bfs` and `bfsCsr` and proves `bfs_missing_start`, `bfs_head`, `bfs_live`, `bfs_nodup`, `bfs_mem_iff_reachable`, and `bfs_distance_monotone` with zero `sorry`.
- **DFS specification and proofs** ([Dfs.lean](GraphinaVerification/Dfs.lean)): Defines executable `dfs` and `dfsCsr` and proves `dfs_missing_start`, `dfs_head`, `dfs_live`, `dfs_nodup`, and `dfs_mem_iff_reachable` with zero `sorry`.
- **Connected components specification and proofs** ([ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean)): Defines executable `connectedComponents` and proves `connectedComponents_nonempty`, `connectedComponents_nodup`, `connectedComponents_disjoint`, `connectedComponents_cover`, and `connectedComponents_same_iff_reachable` with zero `sorry`.
- **Weakly connected components specification and proofs** ([WeaklyConnectedComponents.lean](GraphinaVerification/WeaklyConnectedComponents.lean)): Defines executable `weaklyConnectedComponents` and `weaklyConnectedComponentsCsr` and proves partition and weak-reachability equivalence over symmetrized directed graphs with zero `sorry`.
- **Strongly connected components specification and proofs** ([StronglyConnectedComponents.lean](GraphinaVerification/StronglyConnectedComponents.lean)): Defines executable `stronglyConnectedComponents` and `stronglyConnectedComponentsCsr` via Kosaraju's two-pass algorithm and proves partition, mutual-reachability equivalence, and reverse topological order with zero `sorry`.
- **Bidirectional shortest-path specification and proofs** ([Bidis.lean](GraphinaVerification/Bidis.lean)): Defines executable `bidis` and `bidisCsr` and proves `bidis_some_valid_path`, `bidis_some_shortest`, `bidis_isSome_iff_reachable`, and their CSR corollaries with zero `sorry`.
- **Differential oracle** ([ExportOracle.lean](ExportOracle.lean)): Exports [lean_traversal_oracle.json](../tests/oracle/lean_traversal_oracle.json) from the proved Lean functions, replayed against Rust in [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs) and checked for drift in CI via `make verify-oracle-check`.
- **Rust-to-Lean extraction and refinement** ([extraction/README.md](extraction/README.md)): Extracts `bfs_csr`, `dfs_csr`, `bidis_csr`, `connected_components_csr`, `weakly_connected_components_csr`, and `strongly_connected_components_csr` directly from the `graphina` crate into [BfsCsr.lean](extraction/generated/BfsCsr.lean), [DfsCsr.lean](extraction/generated/DfsCsr.lean), [BidisCsr.lean](extraction/generated/BidisCsr.lean), [ConnectedComponentsCsr.lean](extraction/generated/ConnectedComponentsCsr.lean), [WeaklyConnectedComponentsCsr.lean](extraction/generated/WeaklyConnectedComponentsCsr.lean), and [StronglyConnectedComponentsCsr.lean](extraction/generated/StronglyConnectedComponentsCsr.lean) with zero warnings, checks for drift in CI via `make verify-extraction`, and proves total correctness and exact refinement in [BfsCsrProof.lean](GraphinaVerification/BfsCsrProof.lean), [DfsCsrProof.lean](GraphinaVerification/DfsCsrProof.lean), [BidisCsrProof.lean](GraphinaVerification/BidisCsrProof.lean), [ConnectedComponentsCsrProof.lean](GraphinaVerification/ConnectedComponentsCsrProof.lean), [WeaklyConnectedComponentsCsrProof.lean](GraphinaVerification/WeaklyConnectedComponentsCsrProof.lean), and [StronglyConnectedComponentsCsrProof.lean](GraphinaVerification/StronglyConnectedComponentsCsrProof.lean).

### Build and Test

Nix provides the Lean and Lake versions selected by [lean-toolchain](lean-toolchain).
From the repository root, run the following commands.

```sh
nix develop .#verification
cd verification
lake exe cache get Mathlib.Combinatorics.SimpleGraph.Connectivity.Connected
lake --wfail build
lake --wfail test
```

The cache command downloads compiled mathlib dependencies to avoid building them from source.
Commit `lake-manifest.json` when updating dependencies.
Keep `verification/lean-toolchain` aligned with Aeneas's Lean backend (currently `v4.36.0-rc2`).
Both `nix develop .#verification` and `nix develop .#extraction` use `v4.36.0-rc2` so extracted Lean modules compile directly inside `GraphinaVerification`.
Commit `flake.lock` when changing the Nix tool inputs.
Without Nix, [elan](https://github.com/leanprover/elan) can select the same Lean version from `lean-toolchain`.

After the dependencies are available, `make verify` from the repository root builds the library and runs the Lean test driver.
`make verify-oracle-check` checks that `tests/oracle/lean_traversal_oracle.json` matches `ExportOracle.lean`.
`nix develop .#extraction --command make verify-extraction` checks that the generated Lean files under `verification/extraction/generated/` match the current Rust `bfs_csr`, `dfs_csr`, `bidis_csr`, `connected_components_csr`, `weakly_connected_components_csr`, and `strongly_connected_components_csr` implementations.
The separate verification workflow uses the Nix shells to run all three checks in GitHub Actions.
Rust builds do not require Lean.
Warnings are treated as errors, including warnings for incomplete proofs using `sorry`.

### Proof Boundaries

A theorem about a handwritten Lean model does not by itself establish correctness of the Rust implementation.
Each algorithm proof documents its Rust source, assumptions, graph semantics, and any unproved connection to Rust.
`make verify-extraction` checks that `BfsCsr.lean`, `DfsCsr.lean`, `BidisCsr.lean`, `ConnectedComponentsCsr.lean`, `WeaklyConnectedComponentsCsr.lean`, and `StronglyConnectedComponentsCsr.lean` stay synchronized with Rust, and `BfsCsrProof.lean`, `DfsCsrProof.lean`, `BidisCsrProof.lean`, `ConnectedComponentsCsrProof.lean`, `WeaklyConnectedComponentsCsrProof.lean`, and `StronglyConnectedComponentsCsrProof.lean` prove that the extracted functions terminate without panicking and match `GraphinaVerification.bfsCsr`, `GraphinaVerification.dfsCsr`, `GraphinaVerification.bidisCsr`, `GraphinaVerification.connectedComponents`, `GraphinaVerification.weaklyConnectedComponentsCsr`, and `GraphinaVerification.stronglyConnectedComponentsCsr` on well-formed CSR inputs.
