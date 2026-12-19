## BFS Extraction Pilot and `bfs_csr` Kernel

### Result

Direct extraction of `graphina::traversal::algorithms::bfs_csr` from the `graphina` crate succeeds cleanly with Charon and Aeneas (`-warnings-as-errors`), producing [BfsCsr.lean](generated/BfsCsr.lean).
CI checks for extraction drift on every change to `src/traversal/algorithms.rs` or `verification/` via `make verify-extraction`.

Direct extraction of `BaseGraph::bfs` remains blocked by `BaseGraph::neighbors` and `VecDeque` dependencies; minimal standalone reproducers for both blockers live under [repro/](repro/).

| Target | Charon Exit Status | Aeneas Exit Status | Result |
| --- | --- | --- | --- |
| `graphina::traversal::algorithms::bfs_csr` | 0 | 0 | Clean extraction to [BfsCsr.lean](generated/BfsCsr.lean) with `-warnings-as-errors`. |
| `graphina::traversal::algorithms::bfs` | 0 | 2 | Unsupported arrow type in `BaseGraph::neighbors` and loop fixed-point failure. |
| [repro_arrow_iterator.rs](repro/repro_arrow_iterator.rs) | 0 | 2 | Minimal reproducer of the `impl Iterator<Item = NodeId> + '_` with `.map(NodeId::new)` arrow-type error. |
| [repro_vecdeque_opaque.rs](repro/repro_vecdeque_opaque.rs) | 0 | 0 (warning) | Minimal reproducer showing `VecDeque` produces unknown external definitions in Aeneas. |

### Source and Contract

The extracted kernel is `bfs_csr` in [algorithms.rs](../../src/traversal/algorithms.rs), which takes plain slices (`offsets`, `edges`, `live`, `start`) and uses a `head: usize` cursor into `order: Vec<usize>` instead of `VecDeque`.
`BaseGraph::bfs` in the same file also uses a `head: usize` cursor into `order: Vec<NodeId>` instead of `VecDeque`, while keeping `BaseGraph::neighbors` for petgraph adjacency iteration.
The contract proved in [Bfs.lean](../GraphinaVerification/Bfs.lean) for `bfs` and `bfsCsr` is as follows.

- A missing or removed start node produces an empty vector.
- A live start node is the first node in the result.
- The result contains each node reachable from the start exactly once.
- Directed graphs follow outgoing edges. Undirected graphs allow traversal in either direction.
- Disconnected nodes and removed nodes are absent from the result.
- Self-loops, parallel edges, and cycles do not introduce duplicate visits.
- Nodes appear in nondecreasing unweighted distance from the start. Ties follow the neighbor iteration order.

### Tool Versions

| Tool | Pinned Version |
| --- | --- |
| Aeneas release | `nightly-2026.11.15-1dc8ad3` |
| Aeneas commit | `1dc8ad31b1b062a77c50e29144a6c7bba955fa09` |
| Charon | `0.1.315` |
| Charon commit | `454586e9b770231e66d2062993e632dfc06463e2` |
| Charon Rust toolchain | `nightly-2026-09-17` |
| Aeneas Lean backend | `leanprover/lean4:v4.36.0-rc2` |

The Nix extraction shell builds the pinned Charon and Aeneas commits and supplies Charon's Rust toolchain and `v4.36.0-rc2` directly.
The main Lean verification project in `verification/` stays on `v4.35.0` because `lean4-nix` does not yet ship a `v4.36.0-rc2` manifest.

### Reproduction

Run the commands below from the Graphina repository root to reproduce extraction of `bfs_csr`:

```sh
nix develop .#extraction --command make verify-extraction
```

To run the minimal blocker reproducers manually inside `nix develop .#extraction`:

```sh
charon rustc --preset=aeneas --dest-file /tmp/repro_arrow.llbc -- --crate-type lib verification/extraction/repro/repro_arrow_iterator.rs
aeneas -backend lean /tmp/repro_arrow.llbc -dest /tmp/repro_arrow_lean -namespace ReproArrow -no-progress-bar

charon rustc --preset=aeneas --dest-file /tmp/repro_vecdeque.llbc -- --crate-type lib verification/extraction/repro/repro_vecdeque_opaque.rs
aeneas -backend lean /tmp/repro_vecdeque.llbc -dest /tmp/repro_vecdeque_lean -namespace ReproVecDeque -no-progress-bar
```

### Next Steps

- Align `verification/lean-toolchain` with Aeneas's Lean backend once `lean4-nix` ships a matching manifest so [BfsCsr.lean](generated/BfsCsr.lean) can be imported directly into `GraphinaVerification`.
- Prove refinement between the extracted `traversal.algorithms.bfs_csr` definition in [BfsCsr.lean](generated/BfsCsr.lean) and the proved specification `bfsCsr` in [Bfs.lean](../GraphinaVerification/Bfs.lean).
- Extract additional slice-based kernels (such as `connected_components` and `dijkstra`) using the same CSR pattern.

### References

- [Aeneas Rust-to-Lean guide](https://github.com/AeneasVerif/aeneas/blob/1dc8ad31b1b062a77c50e29144a6c7bba955fa09/documentation/getting-started.md).
- [Pinned release and platform assets](https://github.com/AeneasVerif/aeneas/releases/tag/nightly-2026.11.15-1dc8ad3).
- [Matching Charon commit](https://github.com/AeneasVerif/aeneas/blob/1dc8ad31b1b062a77c50e29144a6c7bba955fa09/charon-pin).
- [Required Lean backend version](https://github.com/AeneasVerif/aeneas/blob/1dc8ad31b1b062a77c50e29144a6c7bba955fa09/backends/lean/lean-toolchain).
