## CSR Extraction Pilot and Verified Kernels

### Result

Direct extraction of `graphina::traversal::algorithms::bfs_csr`, `graphina::traversal::algorithms::dfs_csr`, `graphina::traversal::algorithms::bidis_csr`, `graphina::community::connected_components::connected_components_csr`, `graphina::community::connected_components::weakly_connected_components_csr`, and `graphina::community::connected_components::strongly_connected_components_csr` from the `graphina` crate succeeds cleanly with Charon and Aeneas (`-warnings-as-errors`), producing [BfsCsr.lean](generated/BfsCsr.lean), [DfsCsr.lean](generated/DfsCsr.lean), [BidisCsr.lean](generated/BidisCsr.lean), [ConnectedComponentsCsr.lean](generated/ConnectedComponentsCsr.lean), [WeaklyConnectedComponentsCsr.lean](generated/WeaklyConnectedComponentsCsr.lean), and [StronglyConnectedComponentsCsr.lean](generated/StronglyConnectedComponentsCsr.lean).
CI checks for extraction drift on every change to `src/traversal/algorithms.rs`, `src/community/connected_components.rs`, or `verification/` via `make verify-extraction`.

Direct extraction of `BaseGraph::bfs` remains blocked by `BaseGraph::neighbors` and `VecDeque` dependencies; minimal standalone reproducers for both blockers live under [repro/](repro/).

| Target | Charon Exit Status | Aeneas Exit Status | Result |
| --- | --- | --- | --- |
| `graphina::traversal::algorithms::bfs_csr` | 0 | 0 | Clean extraction to [BfsCsr.lean](generated/BfsCsr.lean) with `-warnings-as-errors`. |
| `graphina::traversal::algorithms::dfs_csr` | 0 | 0 | Clean extraction to [DfsCsr.lean](generated/DfsCsr.lean) with `-warnings-as-errors`. |
| `graphina::traversal::algorithms::bidis_csr` | 0 | 0 | Clean extraction to [BidisCsr.lean](generated/BidisCsr.lean) with `-warnings-as-errors`. |
| `graphina::community::connected_components::connected_components_csr` | 0 | 0 | Clean extraction to [ConnectedComponentsCsr.lean](generated/ConnectedComponentsCsr.lean) with `-warnings-as-errors`. |
| `graphina::community::connected_components::weakly_connected_components_csr` | 0 | 0 | Clean extraction to [WeaklyConnectedComponentsCsr.lean](generated/WeaklyConnectedComponentsCsr.lean) with `-warnings-as-errors`. |
| `graphina::community::connected_components::strongly_connected_components_csr` | 0 | 0 | Clean extraction to [StronglyConnectedComponentsCsr.lean](generated/StronglyConnectedComponentsCsr.lean) with `-warnings-as-errors`. |
| `graphina::traversal::algorithms::bfs` | 0 | 2 | Unsupported arrow type in `BaseGraph::neighbors` and loop fixed-point failure. |
| [repro_arrow_iterator.rs](repro/repro_arrow_iterator.rs) | 0 | 2 | Minimal reproducer of the `impl Iterator<Item = NodeId> + '_` with `.map(NodeId::new)` arrow-type error. |
| [repro_vecdeque_opaque.rs](repro/repro_vecdeque_opaque.rs) | 0 | 0 (warning) | Minimal reproducer showing `VecDeque` produces unknown external definitions in Aeneas. |

### Source and Contract

The extracted traversal kernels are `bfs_csr`, `dfs_csr`, and `bidis_csr` in [algorithms.rs](../../src/traversal/algorithms.rs), and the extracted connectivity kernels are `connected_components_csr`, `weakly_connected_components_csr`, and `strongly_connected_components_csr` in [connected_components.rs](../../src/community/connected_components.rs).
All six kernels take plain slices (`offsets`, `edges`, `live`, plus `rev_offsets` and `rev_edges` for directed kernels) and avoid unsupported standard library types (`VecDeque`, `Vec::pop`, and `MaybeUninit` slice allocation).
`bfs_csr` and `BaseGraph::bfs` use a `head: usize` cursor into `order: Vec<usize>` instead of `VecDeque`.
`dfs_csr` uses pre-allocated `stack_node` and `stack_idx` vectors with an explicit stack pointer `sp: usize` instead of `Vec::pop`, which avoids external axioms in Aeneas.
`connected_components_csr` reuses a shared `visited: Vec<bool>` array across outer loop iterations and scans each newly discovered component with an inner BFS queue cursor.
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

The Nix extraction shell and verification shell both use `v4.36.0-rc2` along with the pinned Charon and Aeneas commits so [BfsCsr.lean](generated/BfsCsr.lean) compiles directly inside `GraphinaVerification`.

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

- Extract additional weighted slice-based kernels (such as `dijkstra`, `bellman_ford`, `kruskal_mst`, and `prim_mst`) using a weighted CSR pattern and prove refinement against their Lean specifications.

### References

- [Aeneas Rust-to-Lean guide](https://github.com/AeneasVerif/aeneas/blob/1dc8ad31b1b062a77c50e29144a6c7bba955fa09/documentation/getting-started.md).
- [Pinned release and platform assets](https://github.com/AeneasVerif/aeneas/releases/tag/nightly-2026.11.15-1dc8ad3).
- [Matching Charon commit](https://github.com/AeneasVerif/aeneas/blob/1dc8ad31b1b062a77c50e29144a6c7bba955fa09/charon-pin).
- [Required Lean backend version](https://github.com/AeneasVerif/aeneas/blob/1dc8ad31b1b062a77c50e29144a6c7bba955fa09/backends/lean/lean-toolchain).
