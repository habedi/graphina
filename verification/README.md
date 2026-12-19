## Graphina Verification

> [!WARNING]
> Verifying Graphina's algorithms is in an early stage.
> Lean model proofs and Rust-to-Lean extraction of `bfs_csr` are active, while full equivalence proofs for the extracted Rust code remain future work.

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
| `connected_components` | Model proved + Lean differential oracle | [ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean) | [connected_components.rs](../src/community/connected_components.rs) | Proves nonemptiness, no duplicates, pairwise disjointness, live-node coverage, and reachability equivalence for `Graph.WellFormed` and `Graph.Symmetric`; Rust `connected_components` is tested against the Lean oracle in `oracle_lean_tests.rs`. |
| `BaseGraph::neighbors` | Extraction blocked (reproduced) | None | [types.rs](../src/core/types.rs) | Uses `impl Iterator<Item = NodeId> + '_` with `.map(NodeId::new)`, which triggers an unsupported arrow-type error in Aeneas; reproduced in [repro_arrow_iterator.rs](extraction/repro/repro_arrow_iterator.rs). |

### Current Scope

- **Graph model** ([Graph.lean](GraphinaVerification/Graph.lean)): Models Graphina's `BaseGraph` invariants (`nodeBound`, `live`, and ordered `neighbors` supporting directed graphs, undirected graphs, self-loops, parallel edges, and removed nodes), `CsrGraph` well-formedness, `ReachableIn`, `Reachable`, `MinDist`, and an equivalence bridge (`toSimpleGraph_reachable_iff`) to mathlib's `SimpleGraph`.
- **BFS specification and proofs** ([Bfs.lean](GraphinaVerification/Bfs.lean)): Defines executable `bfs` and `bfsCsr` and proves `bfs_missing_start`, `bfs_head`, `bfs_live`, `bfs_nodup`, `bfs_mem_iff_reachable`, and `bfs_distance_monotone` with zero `sorry`.
- **Connected components specification and proofs** ([ConnectedComponents.lean](GraphinaVerification/ConnectedComponents.lean)): Defines executable `connectedComponents` and proves `connectedComponents_nonempty`, `connectedComponents_nodup`, `connectedComponents_disjoint`, `connectedComponents_cover`, and `connectedComponents_same_iff_reachable` with zero `sorry`.
- **Differential oracle** ([ExportOracle.lean](ExportOracle.lean)): Exports [lean_traversal_oracle.json](../tests/oracle/lean_traversal_oracle.json) from the proved Lean functions, replayed against Rust in [oracle_lean_tests.rs](../tests/oracle_lean_tests.rs) and checked for drift in CI via `make verify-oracle-check`.
- **Rust-to-Lean extraction and refinement** ([extraction/README.md](extraction/README.md)): Extracts `graphina::traversal::algorithms::bfs_csr` directly from the `graphina` crate into [BfsCsr.lean](extraction/generated/BfsCsr.lean) with zero warnings, checks for drift in CI via `make verify-extraction`, and proves total correctness and exact refinement in [BfsCsrProof.lean](GraphinaVerification/BfsCsrProof.lean).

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
`nix develop .#extraction --command make verify-extraction` checks that `verification/extraction/generated/BfsCsr.lean` matches the current Rust `bfs_csr` implementation.
The separate verification workflow uses the Nix shells to run all three checks in GitHub Actions.
Rust builds do not require Lean.
Warnings are treated as errors, including warnings for incomplete proofs using `sorry`.

### Proof Boundaries

A theorem about a handwritten Lean model does not by itself establish correctness of the Rust implementation.
Each algorithm proof documents its Rust source, assumptions, graph semantics, and any unproved connection to Rust.
`make verify-extraction` checks that `BfsCsr.lean` stays synchronized with `bfs_csr` in Rust, and `BfsCsrProof.lean` proves that the extracted `BfsCsr.lean` function terminates without panicking and matches `GraphinaVerification.bfsCsr` on well-formed CSR inputs.
