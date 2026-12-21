//! Differential oracle tests replaying outputs exported from the proved Lean 4
//! specifications (`verification/ExportOracle.lean`) against Graphina's Rust
//! implementations (`bfs_csr`, `bfs`, and `connected_components`).

#![cfg(all(feature = "traversal", feature = "community"))]

use graphina::community::connected_components::{
    connected_components, connected_components_csr, strongly_connected_components,
    strongly_connected_components_csr, weakly_connected_components,
    weakly_connected_components_csr,
};
use graphina::core::types::{Digraph, Graph, NodeId};
use graphina::traversal::algorithms::{bfs, bfs_csr, bidis, bidis_csr, dfs, dfs_csr};
use serde::Deserialize;
use std::collections::{HashSet, VecDeque};

#[derive(Deserialize)]
struct Corpus {
    cases: Vec<Case>,
}

#[derive(Deserialize)]
struct Case {
    id: String,
    directed: bool,
    node_bound: usize,
    live: Vec<bool>,
    offsets: Vec<usize>,
    edges: Vec<usize>,
    rev_offsets: Vec<usize>,
    rev_edges: Vec<usize>,
    start: usize,
    target: usize,
    bfs_order: Vec<usize>,
    dfs_order: Vec<usize>,
    bidis_path: Option<Vec<usize>>,
    connected_components: Option<Vec<Vec<usize>>>,
    weakly_connected_components: Vec<Vec<usize>>,
    strongly_connected_components: Vec<Vec<usize>>,
}

fn build_csr_from_basegraph<A, W, Ty: graphina::core::types::GraphConstructor<A, W>>(
    graph: &graphina::core::types::BaseGraph<A, W, Ty>,
    node_bound: usize,
) -> (Vec<usize>, Vec<usize>, Vec<bool>) {
    let mut live = vec![false; node_bound];
    let mut offsets = Vec::with_capacity(node_bound + 1);
    offsets.push(0);
    let mut edges = Vec::new();
    for (idx, is_live) in live.iter_mut().enumerate() {
        let mut found = None;
        for (nid, _) in graph.nodes() {
            if nid.index() == idx {
                found = Some(nid);
                break;
            }
        }
        if let Some(nid) = found {
            *is_live = true;
            for nbr in graph.neighbors(nid) {
                edges.push(nbr.index());
            }
        }
        offsets.push(edges.len());
    }
    (offsets, edges, live)
}

fn shortest_distances(
    offsets: &[usize],
    edges: &[usize],
    live: &[bool],
    start: usize,
) -> Vec<Option<usize>> {
    let n = live.len();
    let mut dist = vec![None; n];
    if start >= n || !live[start] {
        return dist;
    }
    let mut q = VecDeque::new();
    dist[start] = Some(0);
    q.push_back(start);
    while let Some(u) = q.pop_front() {
        let d = dist[u].expect("queued node has distance");
        for &v in &edges[offsets[u]..offsets[u + 1]] {
            if v < n && live[v] && dist[v].is_none() {
                dist[v] = Some(d + 1);
                q.push_back(v);
            }
        }
    }
    dist
}

#[test]
fn lean_traversal_oracle_matches_rust() {
    let raw = include_str!("oracle/lean_traversal_oracle.json");
    let corpus: Corpus = serde_json::from_str(raw).expect("valid Lean oracle JSON");
    assert!(!corpus.cases.is_empty());

    for case in &corpus.cases {
        // 1. Exact order match between Lean `bfsCsr`/`dfsCsr` and Rust `bfs_csr`/`dfs_csr`.
        let csr_order = bfs_csr(&case.offsets, &case.edges, &case.live, case.start);
        assert_eq!(
            csr_order, case.bfs_order,
            "bfs_csr mismatch on case '{}'",
            case.id
        );
        let csr_dfs_order = dfs_csr(&case.offsets, &case.edges, &case.live, case.start);
        assert_eq!(
            csr_dfs_order, case.dfs_order,
            "dfs_csr mismatch on case '{}'",
            case.id
        );
        let csr_bidis = bidis_csr(
            &case.offsets,
            &case.edges,
            &case.rev_offsets,
            &case.rev_edges,
            &case.live,
            case.start,
            case.target,
        );
        assert_eq!(
            csr_bidis, case.bidis_path,
            "bidis_csr mismatch on case '{}'",
            case.id
        );
        let csr_wccs = weakly_connected_components_csr(
            &case.offsets,
            &case.edges,
            &case.rev_offsets,
            &case.rev_edges,
            &case.live,
        );
        assert_eq!(
            csr_wccs, case.weakly_connected_components,
            "weakly_connected_components_csr mismatch on case '{}'",
            case.id
        );
        let csr_sccs = strongly_connected_components_csr(
            &case.offsets,
            &case.edges,
            &case.rev_offsets,
            &case.rev_edges,
            &case.live,
        );
        assert_eq!(
            csr_sccs, case.strongly_connected_components,
            "strongly_connected_components_csr mismatch on case '{}'",
            case.id
        );

        // 2. Build BaseGraph (directed or undirected) with matching live nodes and edges.
        if case.directed {
            let mut graph = Digraph::<usize, ()>::new();
            let mut ids = Vec::with_capacity(case.node_bound);
            for i in 0..case.node_bound {
                ids.push(graph.add_node(i));
            }
            for u in 0..case.node_bound {
                if case.live[u] {
                    for &v in &case.edges[case.offsets[u]..case.offsets[u + 1]] {
                        graph.add_edge(ids[u], ids[v], ());
                    }
                }
            }
            for (u, &is_live) in case.live.iter().enumerate() {
                if !is_live {
                    graph.remove_node(ids[u]);
                }
            }

            let actual: Vec<usize> = if case.start < case.node_bound {
                bfs(&graph, ids[case.start])
                    .into_iter()
                    .map(|n| n.index())
                    .collect()
            } else {
                // Out-of-bounds NodeId does not exist in `graph`.
                let oob_id = {
                    let mut tmp = Digraph::<usize, ()>::new();
                    let mut id = tmp.add_node(0);
                    for _ in 0..case.start {
                        id = tmp.add_node(0);
                    }
                    id
                };
                bfs(&graph, oob_id).into_iter().map(|n| n.index()).collect()
            };

            // Same visited set, no duplicates, start first, and non-decreasing distance.
            let actual_set: HashSet<usize> = actual.iter().copied().collect();
            let expected_set: HashSet<usize> = case.bfs_order.iter().copied().collect();
            assert_eq!(
                actual.len(),
                actual_set.len(),
                "duplicates in '{}'",
                case.id
            );
            assert_eq!(actual_set, expected_set, "visited set in '{}'", case.id);
            assert_eq!(
                actual.first(),
                case.bfs_order.first(),
                "head in '{}'",
                case.id
            );

            let dists = shortest_distances(&case.offsets, &case.edges, &case.live, case.start);
            for w in actual.windows(2) {
                assert!(
                    dists[w[0]].unwrap() <= dists[w[1]].unwrap(),
                    "non-monotone BFS distance in '{}'",
                    case.id
                );
            }

            // Exact match against `bfs_csr`/`dfs_csr` built from `graph.neighbors`.
            let (g_offsets, g_edges, g_live) = build_csr_from_basegraph(&graph, case.node_bound);
            if case.start < case.node_bound {
                assert_eq!(
                    actual,
                    bfs_csr(&g_offsets, &g_edges, &g_live, ids[case.start].index()),
                    "bfs vs bfs_csr mismatch on '{}'",
                    case.id
                );
                let actual_dfs: Vec<usize> = dfs(&graph, ids[case.start])
                    .into_iter()
                    .map(|n| n.index())
                    .collect();
                let actual_dfs_set: HashSet<usize> = actual_dfs.iter().copied().collect();
                let expected_dfs_set: HashSet<usize> = case.dfs_order.iter().copied().collect();
                assert_eq!(
                    actual_dfs.len(),
                    actual_dfs_set.len(),
                    "dfs duplicates in '{}'",
                    case.id
                );
                assert_eq!(actual_dfs_set, expected_dfs_set, "dfs set in '{}'", case.id);
                assert_eq!(
                    actual_dfs.first(),
                    case.dfs_order.first(),
                    "dfs head in '{}'",
                    case.id
                );
                assert_eq!(
                    actual_dfs,
                    dfs_csr(&g_offsets, &g_edges, &g_live, ids[case.start].index()),
                    "dfs vs dfs_csr mismatch on '{}'",
                    case.id
                );
                if case.target < case.node_bound && case.live[case.target] {
                    let actual_bidis: Option<Vec<usize>> =
                        bidis(&graph, ids[case.start], ids[case.target])
                            .map(|p| p.into_iter().map(|n| n.index()).collect());
                    assert_eq!(
                        actual_bidis.as_ref().map(|p| p.len()),
                        case.bidis_path.as_ref().map(|p| p.len()),
                        "bidis shortest length mismatch on '{}'",
                        case.id
                    );
                }
            }
            let mut actual_wccs: Vec<Vec<usize>> = weakly_connected_components(&graph)
                .into_iter()
                .map(|comp| {
                    let mut v: Vec<usize> = comp.into_iter().map(|n| n.index()).collect();
                    v.sort_unstable();
                    v
                })
                .collect();
            actual_wccs.sort();
            let mut norm_expected_wccs: Vec<Vec<usize>> = case
                .weakly_connected_components
                .iter()
                .map(|comp| {
                    let mut v = comp.clone();
                    v.sort_unstable();
                    v
                })
                .collect();
            norm_expected_wccs.sort();
            assert_eq!(
                actual_wccs, norm_expected_wccs,
                "weakly_connected_components mismatch on '{}'",
                case.id
            );
            let mut actual_sccs: Vec<Vec<usize>> = strongly_connected_components(&graph)
                .into_iter()
                .map(|comp| {
                    let mut v: Vec<usize> = comp.into_iter().map(|n| n.index()).collect();
                    v.sort_unstable();
                    v
                })
                .collect();
            actual_sccs.sort();
            let mut norm_expected_sccs: Vec<Vec<usize>> = case
                .strongly_connected_components
                .iter()
                .map(|comp| {
                    let mut v = comp.clone();
                    v.sort_unstable();
                    v
                })
                .collect();
            norm_expected_sccs.sort();
            assert_eq!(
                actual_sccs, norm_expected_sccs,
                "strongly_connected_components mismatch on '{}'",
                case.id
            );
        } else {
            let mut graph = Graph::<usize, ()>::new();
            let mut ids: Vec<NodeId> = Vec::with_capacity(case.node_bound);
            for i in 0..case.node_bound {
                ids.push(graph.add_node(i));
            }
            for u in 0..case.node_bound {
                if case.live[u] {
                    for &v in &case.edges[case.offsets[u]..case.offsets[u + 1]] {
                        // Add each undirected edge once (u <= v) to mirror the symmetric CSR.
                        if u <= v {
                            graph.add_edge(ids[u], ids[v], ());
                        }
                    }
                }
            }
            for (u, &is_live) in case.live.iter().enumerate() {
                if !is_live {
                    graph.remove_node(ids[u]);
                }
            }

            let actual: Vec<usize> = if case.start < case.node_bound {
                bfs(&graph, ids[case.start])
                    .into_iter()
                    .map(|n| n.index())
                    .collect()
            } else {
                let mut tmp = Graph::<usize, ()>::new();
                let mut id = tmp.add_node(0);
                for _ in 0..case.start {
                    id = tmp.add_node(0);
                }
                bfs(&graph, id).into_iter().map(|n| n.index()).collect()
            };

            let actual_set: HashSet<usize> = actual.iter().copied().collect();
            let expected_set: HashSet<usize> = case.bfs_order.iter().copied().collect();
            assert_eq!(
                actual.len(),
                actual_set.len(),
                "duplicates in '{}'",
                case.id
            );
            assert_eq!(actual_set, expected_set, "visited set in '{}'", case.id);
            assert_eq!(
                actual.first(),
                case.bfs_order.first(),
                "head in '{}'",
                case.id
            );

            let dists = shortest_distances(&case.offsets, &case.edges, &case.live, case.start);
            for w in actual.windows(2) {
                assert!(
                    dists[w[0]].unwrap() <= dists[w[1]].unwrap(),
                    "non-monotone BFS distance in '{}'",
                    case.id
                );
            }

            let (g_offsets, g_edges, g_live) = build_csr_from_basegraph(&graph, case.node_bound);
            if case.start < case.node_bound {
                assert_eq!(
                    actual,
                    bfs_csr(&g_offsets, &g_edges, &g_live, ids[case.start].index()),
                    "bfs vs bfs_csr mismatch on '{}'",
                    case.id
                );
                let actual_dfs: Vec<usize> = dfs(&graph, ids[case.start])
                    .into_iter()
                    .map(|n| n.index())
                    .collect();
                let actual_dfs_set: HashSet<usize> = actual_dfs.iter().copied().collect();
                let expected_dfs_set: HashSet<usize> = case.dfs_order.iter().copied().collect();
                assert_eq!(
                    actual_dfs.len(),
                    actual_dfs_set.len(),
                    "dfs duplicates in '{}'",
                    case.id
                );
                assert_eq!(actual_dfs_set, expected_dfs_set, "dfs set in '{}'", case.id);
                assert_eq!(
                    actual_dfs.first(),
                    case.dfs_order.first(),
                    "dfs head in '{}'",
                    case.id
                );
                assert_eq!(
                    actual_dfs,
                    dfs_csr(&g_offsets, &g_edges, &g_live, ids[case.start].index()),
                    "dfs vs dfs_csr mismatch on '{}'",
                    case.id
                );
                if case.target < case.node_bound && case.live[case.target] {
                    let actual_bidis: Option<Vec<usize>> =
                        bidis(&graph, ids[case.start], ids[case.target])
                            .map(|p| p.into_iter().map(|n| n.index()).collect());
                    assert_eq!(
                        actual_bidis.as_ref().map(|p| p.len()),
                        case.bidis_path.as_ref().map(|p| p.len()),
                        "bidis shortest length mismatch on '{}'",
                        case.id
                    );
                }
            }
            let mut actual_wccs: Vec<Vec<usize>> = weakly_connected_components(&graph)
                .into_iter()
                .map(|comp| {
                    let mut v: Vec<usize> = comp.into_iter().map(|n| n.index()).collect();
                    v.sort_unstable();
                    v
                })
                .collect();
            actual_wccs.sort();
            let mut norm_expected_wccs: Vec<Vec<usize>> = case
                .weakly_connected_components
                .iter()
                .map(|comp| {
                    let mut v = comp.clone();
                    v.sort_unstable();
                    v
                })
                .collect();
            norm_expected_wccs.sort();
            assert_eq!(
                actual_wccs, norm_expected_wccs,
                "weakly_connected_components mismatch on '{}'",
                case.id
            );
            let mut actual_sccs: Vec<Vec<usize>> = strongly_connected_components(&graph)
                .into_iter()
                .map(|comp| {
                    let mut v: Vec<usize> = comp.into_iter().map(|n| n.index()).collect();
                    v.sort_unstable();
                    v
                })
                .collect();
            actual_sccs.sort();
            let mut norm_expected_sccs: Vec<Vec<usize>> = case
                .strongly_connected_components
                .iter()
                .map(|comp| {
                    let mut v = comp.clone();
                    v.sort_unstable();
                    v
                })
                .collect();
            norm_expected_sccs.sort();
            assert_eq!(
                actual_sccs, norm_expected_sccs,
                "strongly_connected_components mismatch on '{}'",
                case.id
            );

            if let Some(expected_ccs) = &case.connected_components {
                let csr_ccs = connected_components_csr(&case.offsets, &case.edges, &case.live);
                assert_eq!(
                    &csr_ccs, expected_ccs,
                    "connected_components_csr mismatch on case '{}'",
                    case.id
                );
                let mut actual_ccs: Vec<Vec<usize>> = connected_components(&graph)
                    .into_iter()
                    .map(|comp| {
                        let mut v: Vec<usize> = comp.into_iter().map(|n| n.index()).collect();
                        v.sort_unstable();
                        v
                    })
                    .collect();
                actual_ccs.sort();

                let mut norm_expected: Vec<Vec<usize>> = expected_ccs
                    .iter()
                    .map(|comp| {
                        let mut v = comp.clone();
                        v.sort_unstable();
                        v
                    })
                    .collect();
                norm_expected.sort();

                assert_eq!(
                    actual_ccs, norm_expected,
                    "connected_components mismatch on case '{}'",
                    case.id
                );
            }
        }
    }
}
