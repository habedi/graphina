## Graphina Verification

> [!WARNING]
> Verifying Graphina's algorithms is in an early stage.
> The CSR kernels `bfs_csr`, `dfs_csr`, and `connected_components_csr` have Tier 4 refinement proofs, while `BaseGraph` adapters and remaining algorithms remain future work.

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
| `connected_components` | Model proved + Lean differential oracle | [ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean) | [connected_components.rs](../src/community/connected_components.rs) | Proves nonemptiness, no duplicates, pairwise disjointness, live-node coverage, and reachability equivalence for `Graph.WellFormed` and `Graph.Symmetric`; Rust `connected_components` is tested against the Lean oracle in `oracle_lean_tests.rs`. |
| `connected_components_csr` | Tier 4 (Refinement proved) | [ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean), [ConnectedComponentsCsr.lean](extraction/generated/ConnectedComponentsCsr.lean), [ConnectedComponentsCsrProof.lean](GraphinaVerification/ConnectedComponentsCsrProof.lean) | [connected_components.rs](../src/community/connected_components.rs) | Slice-based CSR kernel reuses a shared visited vector across components; `ConnectedComponentsCsrProof.lean` proves unconditional termination (`connected_components_csr_total`), exact refinement against `connectedComponents` (`connected_components_csr_refines_spec`), and component partition corollaries directly on the extracted Rust function. |
| `BaseGraph::neighbors` | Extraction blocked (reproduced) | None | [types.rs](../src/core/types.rs) | Uses `impl Iterator<Item = NodeId> + '_` with `.map(NodeId::new)`, which triggers an unsupported arrow-type error in Aeneas; reproduced in [repro_arrow_iterator.rs](extraction/repro/repro_arrow_iterator.rs). |

### Current Scope

- **Graph model** ([Graph.lean](GraphinaVerification/Graph.lean)): Models Graphina's `BaseGraph` invariants (`nodeBound`, `live`, and ordered `neighbors` supporting directed graphs, undirected graphs, self-loops, parallel edges, and removed nodes), `CsrGraph` well-formedness, `ReachableIn`, `Reachable`, `MinDist`, and an equivalence bridge (`toSimpleGraph_reachable_iff`) to mathlib's `SimpleGraph`.
- **BFS specification and proofs** ([Bfs.lean](GraphinaVerification/Bfs.lean)): Defines executable `bfs` and `bfsCsr` and proves `bfs_missing_start`, `bfs_head`, `bfs_live`, `bfs_nodup`, `bfs_mem_iff_reachable`, and `bfs_distance_monotone` with zero `sorry`.
- **DFS specification and proofs** ([Dfs.lean](GraphinaVerification/Dfs.lean)): Defines executable `dfs` and `dfsCsr` and proves `dfs_missing_start`, `dfs_head`, `dfs_live`, `dfs_nodup`, and `dfs_mem_iff_reachable` with zero `sorry`.
- **Connected components specification and proofs** ([ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean)): Defines executable `connectedComponents` and proves `connectedComponents_nonempty`, `connectedComponents_nodup`, `connectedComponents_disjoint`, `connectedComponents_cover`, and `connectedComponents_same_iff_reachable` with zero `sorry`.
- **Differential oracle** ([ExportOracle.lean](ExportOracle.lean)): Exports [lean_traversal_oracle.json](../tests/oracle/lean_traversal_oracle.json) from the proved Lean functions, replayed against Rust in [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs) and checked for drift in CI via `make verify-oracle-check`.
- **Rust-to-Lean extraction and refinement** ([extraction/README.md](extraction/README.md)): Extracts `bfs_csr`, `dfs_csr`, and `connected_components_csr` directly from the `graphina` crate into [BfsCsr.lean](extraction/generated/BfsCsr.lean), [DfsCsr.lean](extraction/generated/DfsCsr.lean), and [ConnectedComponentsCsr.lean](extraction/generated/ConnectedComponentsCsr.lean) with zero warnings, checks for drift in CI via `make verify-extraction`, and proves total correctness and exact refinement in [BfsCsrProof.lean](GraphinaVerification/BfsCsrProof.lean), [DfsCsrProof.lean](GraphinaVerification/DfsCsrProof.lean), and [ConnectedComponentsCsrProof.lean](GraphinaVerification/ConnectedComponentsCsrProof.lean).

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
`nix develop .#extraction --command make verify-extraction` checks that the generated Lean files under `verification/extraction/generated/` match the current Rust `bfs_csr`, `dfs_csr`, and `connected_components_csr` implementations.
The separate verification workflow uses the Nix shells to run all three checks in GitHub Actions.
Rust builds do not require Lean.
Warnings are treated as errors, including warnings for incomplete proofs using `sorry`.

### Proof Boundaries

A theorem about a handwritten Lean model does not by itself establish correctness of the Rust implementation.
Each algorithm proof documents its Rust source, assumptions, graph semantics, and any unproved connection to Rust.
`make verify-extraction` checks that `BfsCsr.lean`, `DfsCsr.lean`, and `ConnectedComponentsCsr.lean` stay synchronized with Rust, and `BfsCsrProof.lean`, `DfsCsrProof.lean`, and `ConnectedComponentsCsrProof.lean` prove that the extracted functions terminate without panicking and match `GraphinaVerification.bfsCsr`, `GraphinaVerification.dfsCsr`, and `GraphinaVerification.connectedComponents` on well-formed CSR inputs.
