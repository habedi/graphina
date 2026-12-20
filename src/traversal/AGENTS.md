# `traversal` Semantics

Non-obvious semantics, return-type choices, and edge-case behavior for this module. Crate-wide rules live in the
root AGENTS.md; every function here is gated behind the module's feature flag unless the module is `core`.

- `bfs(graph, start) -> Vec<NodeId>` and `dfs(graph, start) -> Vec<NodeId>`: visitation order; empty vector for a missing start node.
- `bfs_csr(offsets, edges, live, start) -> Vec<usize>` and `dfs_csr(offsets, edges, live, start) -> Vec<usize>`: slice-based CSR BFS and DFS kernels used for Rust-to-Lean extraction; return empty vector if `start` is out of bounds, not live, or `offsets` is too short.
- `iddfs(graph, start, target, max_depth) -> Option<Vec<NodeId>>` and `bidis(graph, start, target) -> Option<Vec<NodeId>>`: return the path or `None`;
  `bidis` returns the unweighted shortest path. `bidis_csr(offsets, edges, rev_offsets, rev_edges, live, start, target) -> Option<Vec<usize>>` is the
  slice-based CSR kernel used for Rust-to-Lean extraction. The `try_iddfs` and `try_bidirectional_search` variants return `Result<Vec<NodeId>>`,
  validating node existence (`node_not_found`) and distinguishing `no_path`.
