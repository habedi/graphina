/*!
# Graph Traversal Algorithms

Graph traversal algorithms.
The algorithms include:

- **Breadth-First Search (BFS):**
  Traverses a graph level-by-level starting from a specified node.

- **Depth-First Search (DFS):**
  Recursively traverses a graph depth-first starting from a specified node.

- **Iterative Deepening Depth-First Search (IDDFS):**
  Combines the space efficiency of DFS with the optimality of BFS by iteratively deepening the search.

- **Bidirectional Search:**
  Simultaneously searches from the start and target nodes, potentially reducing search time by meeting in the middle.

For the search-based algorithms that find a path (IDDFS and Bidirectional Search), additional "try"
variants are provided that return a `Result` and use `graphina::core::error::GraphinaError::NoPath`
if no valid path exists.
*/

use crate::core::error::{GraphinaError, Result};
use crate::core::types::{BaseGraph, GraphConstructor, NodeId, NodeMap, NodeSet};
use petgraph::visit::NodeIndexable;
use std::collections::VecDeque;

/// Performs a breadth-first search (BFS) starting from `start`.
///
/// Returns a vector of nodes in the order they were visited.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `start` - The starting node identifier.
///
/// # Complexity
///
/// - **Time:** O(V + E)
/// - **Space:** O(V)
///
/// # Example
///
/// ```rust
/// use graphina::core::types::{Graph, NodeId};
/// use graphina::traversal::bfs;
///
/// // Create a simple undirected graph with integer nodes.
/// let mut graph = Graph::<i32, ()>::new();
/// let n1 = graph.add_node(1);
/// let n2 = graph.add_node(2);
/// graph.add_edge(n1, n2, ());
///
/// let order = bfs(&graph, n1);
/// println!("BFS Order: {:?}", order);
/// ```
pub fn bfs<A, W, Ty>(graph: &BaseGraph<A, W, Ty>, start: NodeId) -> Vec<NodeId>
where
    Ty: GraphConstructor<A, W>,
{
    // Check if start node exists in the graph
    if graph.node_attr(start).is_none() {
        return Vec::new();
    }

    // Index-keyed visited flags sized to the node-index upper bound, so membership
    // is an O(1) array test with no hashing. Neighbor iteration order is unchanged,
    // so the visitation order matches the hash-set version exactly.
    let mut visited = vec![false; graph.as_petgraph().node_bound()];
    let mut order = Vec::new();

    visited[start.index()] = true;
    order.push(start);

    let mut head = 0usize;
    while head < order.len() {
        let node = order[head];
        head += 1;
        for neighbor in graph.neighbors(node) {
            let ni = neighbor.index();
            if !visited[ni] {
                visited[ni] = true;
                order.push(neighbor);
            }
        }
    }
    order
}

/// Performs a breadth-first search (BFS) over a Compressed Sparse Row (CSR) graph.
///
/// This slice-based kernel is the verification target for Rust-to-Lean extraction.
/// Returns an empty vector if `start` is out of bounds, not live, or `offsets` is too short.
///
/// # Example
///
/// ```rust
/// use graphina::traversal::bfs_csr;
///
/// let offsets = [0, 2, 3, 3];
/// let edges = [1, 2, 2];
/// let live = [true, true, true];
/// assert_eq!(bfs_csr(&offsets, &edges, &live, 0), vec![0, 1, 2]);
/// ```
pub fn bfs_csr(offsets: &[usize], edges: &[usize], live: &[bool], start: usize) -> Vec<usize> {
    let n = live.len();
    if start >= n || !live[start] || offsets.len() <= n {
        return Vec::new();
    }

    let mut visited = vec![false; n];
    let mut order = Vec::new();
    visited[start] = true;
    order.push(start);

    let mut head = 0usize;
    while head < order.len() {
        let u = order[head];
        head += 1;
        let start_e = offsets[u];
        let end_e = offsets[u + 1];
        let mut idx = start_e;
        while idx < end_e && idx < edges.len() {
            let v = edges[idx];
            if v < n && live[v] && !visited[v] {
                visited[v] = true;
                order.push(v);
            }
            idx += 1;
        }
    }
    order
}

/// Performs a depth-first search (DFS) starting from `start`.
///
/// Returns a vector of nodes in the order they were first visited.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `start` - The starting node identifier.
///
/// # Complexity
///
/// - **Time:** O(V + E)
/// - **Space:** O(V)
///
/// # Example
///
/// ```rust
/// use graphina::core::types::{Graph, NodeId};
/// use graphina::traversal::dfs;
///
/// // Create a simple undirected graph.
/// let mut graph = Graph::<i32, ()>::new();
/// let n1 = graph.add_node(1);
/// let n2 = graph.add_node(2);
/// graph.add_edge(n1, n2, ());
///
/// let order = dfs(&graph, n1);
/// println!("DFS Order: {:?}", order);
/// ```
pub fn dfs<A, W, Ty>(graph: &BaseGraph<A, W, Ty>, start: NodeId) -> Vec<NodeId>
where
    Ty: GraphConstructor<A, W>,
{
    // Check if start node exists in the graph
    if graph.node_attr(start).is_none() {
        return Vec::new();
    }

    // Index-keyed visited flags (see `bfs`). The traversal is iterative with an
    // explicit stack of neighbor iterators, which reproduces the recursive
    // preorder exactly while keeping the stack depth on the heap: recursion one
    // frame per node overflows the thread stack on deep graphs such as long
    // paths.
    let mut visited = vec![false; graph.as_petgraph().node_bound()];
    let mut order = Vec::new();

    visited[start.index()] = true;
    order.push(start);
    let mut stack = vec![graph.neighbors(start)];
    while let Some(neighbors) = stack.last_mut() {
        if let Some(next) = neighbors.next() {
            if !visited[next.index()] {
                visited[next.index()] = true;
                order.push(next);
                stack.push(graph.neighbors(next));
            }
        } else {
            stack.pop();
        }
    }
    order
}

/// Performs an iterative preorder depth-first search (DFS) over a Compressed Sparse Row (CSR) graph.
///
/// This slice-based kernel is the verification target for Rust-to-Lean extraction.
/// Returns an empty vector if `start` is out of bounds, not live, or `offsets` is too short.
///
/// # Example
///
/// ```rust
/// use graphina::traversal::dfs_csr;
///
/// let offsets = [0, 2, 3, 3];
/// let edges = [1, 2, 2];
/// let live = [true, true, true];
/// assert_eq!(dfs_csr(&offsets, &edges, &live, 0), vec![0, 1, 2]);
/// ```
pub fn dfs_csr(offsets: &[usize], edges: &[usize], live: &[bool], start: usize) -> Vec<usize> {
    let n = live.len();
    if start >= n || !live[start] || offsets.len() <= n {
        return Vec::new();
    }

    let mut visited = vec![false; n];
    let mut order = Vec::new();
    let mut stack_node = vec![0usize; n];
    let mut stack_idx = vec![0usize; n];

    visited[start] = true;
    order.push(start);
    stack_node[0] = start;
    stack_idx[0] = offsets[start];
    let mut sp = 1usize;

    while sp > 0 {
        let top = sp - 1;
        let u = stack_node[top];
        let idx = stack_idx[top];
        let end_e = offsets[u + 1];
        if idx < end_e && idx < edges.len() {
            stack_idx[top] = idx + 1;
            let v = edges[idx];
            if v < n && live[v] && !visited[v] {
                visited[v] = true;
                order.push(v);
                stack_node[sp] = v;
                stack_idx[sp] = offsets[v];
                sp += 1;
            }
        } else {
            sp -= 1;
        }
    }
    order
}

/// Performs iterative deepening depth-first search (IDDFS) to find a path from `start` to `target`.
///
/// The search is executed with increasing depth limits until `max_depth` is reached.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `start` - The starting node identifier.
/// * `target` - The target node identifier.
/// * `max_depth` - The maximum depth to search.
///
/// # Returns
///
/// An `Option` containing the path as a vector of `NodeId` if found, or `None` if no path exists within the given depth.
///
/// # Complexity
///
/// - **Time:** In the worst-case, O(b^d) where `b` is the branching factor and `d` is the depth of the solution.
/// - **Space:** O(d), where `d` is the maximum search depth.
///
/// # Example
///
/// ```rust
/// use graphina::core::types::{Graph, NodeId};
/// use graphina::traversal::iddfs;
///
/// // Create a simple undirected graph.
/// let mut graph = Graph::<i32, ()>::new();
/// let n1 = graph.add_node(1);
/// let n2 = graph.add_node(2);
/// let n3 = graph.add_node(3);
/// graph.add_edge(n1, n2, ());
/// graph.add_edge(n2, n3, ());
///
/// let path = iddfs(&graph, n1, n3, 5);
/// assert!(path.is_some());
/// ```
pub fn iddfs<A, W, Ty>(
    graph: &BaseGraph<A, W, Ty>,
    start: NodeId,
    target: NodeId,
    max_depth: usize,
) -> Option<Vec<NodeId>>
where
    Ty: GraphConstructor<A, W>,
{
    for depth in 0..=max_depth {
        let mut path = Vec::new();
        let mut visited = NodeSet::default();
        if dls(graph, start, target, depth, &mut visited, &mut path) {
            return Some(path);
        }
    }
    None
}

/// "Try" variant of `iddfs` that returns a `Result`, using a `GraphinaNoPath` exception
/// if no path is found within the given depth.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `start` - The starting node identifier.
/// * `target` - The target node identifier.
/// * `max_depth` - The maximum depth to search.
///
/// # Returns
///
/// `Ok(Vec<NodeId>)` if a path is found; otherwise, `Err(GraphinaNoPath)`.
///
/// # Example
///
/// ```rust
/// use graphina::core::types::{Graph, NodeId};
/// use graphina::traversal::try_iddfs;
///
/// let mut graph = Graph::<i32, ()>::new();
/// let n1 = graph.add_node(1);
/// let n2 = graph.add_node(2);
/// let n3 = graph.add_node(3);
/// graph.add_edge(n1, n2, ());
/// graph.add_edge(n2, n3, ());
///
/// let result = try_iddfs(&graph, n1, n3, 5);
/// match result {
///     Ok(path) => println!("IDDFS Path: {:?}", path),
///     Err(err) => println!("Error: {}", err),
/// }
/// ```
pub fn try_iddfs<A, W, Ty>(
    graph: &BaseGraph<A, W, Ty>,
    start: NodeId,
    target: NodeId,
    max_depth: usize,
) -> Result<Vec<NodeId>>
where
    Ty: GraphConstructor<A, W>,
{
    // Check if start and target nodes exist in the graph
    if graph.node_attr(start).is_none() || graph.node_attr(target).is_none() {
        return Err(GraphinaError::node_not_found(
            "Start or target node not found",
        ));
    }

    for depth in 0..=max_depth {
        let mut path = Vec::new();
        let mut visited = NodeSet::default();
        if dls(graph, start, target, depth, &mut visited, &mut path) {
            return Ok(path);
        }
    }
    Err(GraphinaError::no_path(format!(
        "No path found from {} to {} within depth {}",
        start.index(),
        target.index(),
        max_depth
    )))
}

/// Depth-limited search helper for IDDFS.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `current` - The current node identifier.
/// * `target` - The target node identifier.
/// * `depth` - The current depth limit.
/// * `visited` - A mutable set of visited nodes.
/// * `path` - A mutable vector representing the current path.
///
/// # Returns
///
/// `true` if the target is found within the current depth, otherwise `false`.
fn dls<A, W, Ty>(
    graph: &BaseGraph<A, W, Ty>,
    current: NodeId,
    target: NodeId,
    depth: usize,
    visited: &mut NodeSet,
    path: &mut Vec<NodeId>,
) -> bool
where
    Ty: GraphConstructor<A, W>,
{
    path.push(current);
    visited.insert(current);

    if current == target {
        return true;
    }

    if depth > 0 {
        for neighbor in graph.neighbors(current) {
            if !visited.contains(&neighbor)
                && dls(graph, neighbor, target, depth - 1, visited, path)
            {
                return true;
            }
        }
    }

    path.pop();
    visited.remove(&current);
    false
}

/// Performs a bidirectional search between `start` and `target`.
///
/// This algorithm expands both from the start and the target nodes, checking for an intersection to reconstruct the shortest path.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `start` - The starting node identifier.
/// * `target` - The target node identifier.
///
/// # Complexity
///
/// - **Time:** On average O(b^(d/2)), but in the worst-case O(b^d) where `b` is the branching factor and `d` is the distance between nodes.
/// - **Space:** O(b^(d/2)), where `b` is the branching factor and `d` is the distance between nodes.
///
/// # Returns
///
/// An `Option` containing the shortest path (as a vector of `NodeId`) if found, or `None` if no path exists.
///
/// # Example
///
/// ```rust
/// use graphina::core::types::{Graph, NodeId};
/// use graphina::traversal::bidis;
///
/// let mut graph = Graph::<i32, ()>::new();
/// let n1 = graph.add_node(1);
/// let n2 = graph.add_node(2);
/// let n3 = graph.add_node(3);
/// graph.add_edge(n1, n2, ());
/// graph.add_edge(n2, n3, ());
///
/// let path = bidis(&graph, n1, n3);
/// assert!(path.is_some());
/// ```
pub fn bidis<A, W, Ty>(
    graph: &BaseGraph<A, W, Ty>,
    start: NodeId,
    target: NodeId,
) -> Option<Vec<NodeId>>
where
    Ty: GraphConstructor<A, W>,
{
    if start == target {
        return Some(vec![start]);
    }

    let mut forward_queue = VecDeque::new();
    let mut backward_queue = VecDeque::new();

    let mut forward_parents: NodeMap<Option<NodeId>> = NodeMap::default();
    let mut backward_parents: NodeMap<Option<NodeId>> = NodeMap::default();

    let mut forward_visited = NodeSet::default();
    let mut backward_visited = NodeSet::default();

    // Track the current frontier separately from visited
    let mut forward_frontier = NodeSet::default();
    let mut backward_frontier = NodeSet::default();

    forward_queue.push_back(start);
    forward_visited.insert(start);
    forward_frontier.insert(start);
    forward_parents.insert(start, None);

    backward_queue.push_back(target);
    backward_visited.insert(target);
    backward_frontier.insert(target);
    backward_parents.insert(target, None);

    let mut meeting_node = None;

    while !forward_queue.is_empty() && !backward_queue.is_empty() {
        // Check for intersection in current frontiers
        if let Some(&meet) = forward_frontier.intersection(&backward_frontier).next() {
            meeting_node = Some(meet);
            break;
        }

        // Clear previous frontier and expand forward one level
        forward_frontier.clear();
        let forward_level = forward_queue.len();
        for _ in 0..forward_level {
            if let Some(current) = forward_queue.pop_front() {
                for neighbor in graph.neighbors(current) {
                    if forward_visited.insert(neighbor) {
                        forward_queue.push_back(neighbor);
                        forward_frontier.insert(neighbor);
                        forward_parents.insert(neighbor, Some(current));
                    }
                }
            }
        }

        // Check if forward frontier intersects with backward visited
        if let Some(&meet) = forward_frontier.intersection(&backward_visited).next() {
            meeting_node = Some(meet);
            break;
        }

        // Clear previous frontier and expand backward one level
        backward_frontier.clear();
        let backward_level = backward_queue.len();
        for _ in 0..backward_level {
            if let Some(current) = backward_queue.pop_front() {
                for neighbor in get_backward_neighbors(graph, current) {
                    if backward_visited.insert(neighbor) {
                        backward_queue.push_back(neighbor);
                        backward_frontier.insert(neighbor);
                        backward_parents.insert(neighbor, Some(current));
                    }
                }
            }
        }

        // Check if backward frontier intersects with forward visited
        if let Some(&meet) = backward_frontier.intersection(&forward_visited).next() {
            meeting_node = Some(meet);
            break;
        }
    }

    if let Some(meet) = meeting_node {
        // Reconstruct the path from start to the meeting node.
        let mut forward_path = Vec::new();
        let mut cur = meet;
        while let Some(&Some(parent)) = forward_parents.get(&cur) {
            forward_path.push(cur);
            cur = parent;
        }
        forward_path.push(start);
        forward_path.reverse();

        // Reconstruct the path from the meeting node to target.
        let mut backward_path = Vec::new();
        cur = meet;
        while let Some(&Some(parent)) = backward_parents.get(&cur) {
            backward_path.push(parent);
            cur = parent;
        }

        let mut full_path = forward_path;
        full_path.extend(backward_path);
        return Some(full_path);
    }

    None
}

/// Performs a bidirectional unweighted shortest-path search over a Compressed Sparse Row (CSR)
/// graph and its transpose CSR graph `(rev_offsets, rev_edges)`.
///
/// This slice-based kernel is the verification target for Rust-to-Lean extraction.
/// Returns `None` if `start` or `target` is out of bounds, not live, `offsets` or `rev_offsets`
/// is too short for `live`, or no directed path exists from `start` to `target`.
///
/// # Example
///
/// ```rust
/// use graphina::traversal::algorithms::bidis_csr;
///
/// let offsets = [0, 1, 2, 3, 3];
/// let edges = [1, 2, 3];
/// let rev_offsets = [0, 0, 1, 2, 3];
/// let rev_edges = [0, 1, 2];
/// let live = [true, true, true, true];
/// assert_eq!(
///     bidis_csr(&offsets, &edges, &rev_offsets, &rev_edges, &live, 0, 3),
///     Some(vec![0, 1, 2, 3])
/// );
/// ```
// Avoid `vec![start]` inside `bidis_csr` so Aeneas extraction does not pull in `MaybeUninit`.
#[allow(clippy::vec_init_then_push)]
pub fn bidis_csr(
    offsets: &[usize],
    edges: &[usize],
    rev_offsets: &[usize],
    rev_edges: &[usize],
    live: &[bool],
    start: usize,
    target: usize,
) -> Option<Vec<usize>> {
    let n = live.len();
    if start >= n || target >= n || !live[start] || !live[target] {
        return None;
    }
    if start == target {
        let mut path = Vec::new();
        path.push(start);
        return Some(path);
    }
    if offsets.len() <= n || rev_offsets.len() <= n {
        return None;
    }

    let mut fwd_vis = vec![false; n];
    let mut bwd_vis = vec![false; n];
    let mut fwd_parent = vec![n; n];
    let mut bwd_parent = vec![n; n];

    let mut fwd_queue = Vec::new();
    let mut bwd_queue = Vec::new();
    fwd_vis[start] = true;
    bwd_vis[target] = true;
    fwd_queue.push(start);
    bwd_queue.push(target);

    let mut fwd_head = 0usize;
    let mut bwd_head = 0usize;
    let mut meet = n;

    while meet == n && fwd_head < fwd_queue.len() && bwd_head < bwd_queue.len() {
        let fwd_end = fwd_queue.len();
        while meet == n && fwd_head < fwd_end {
            let u = fwd_queue[fwd_head];
            fwd_head += 1;
            let mut idx = offsets[u];
            let end_e = offsets[u + 1];
            while meet == n && idx < end_e && idx < edges.len() {
                let v = edges[idx];
                if v < n && live[v] && !fwd_vis[v] {
                    fwd_vis[v] = true;
                    fwd_parent[v] = u;
                    fwd_queue.push(v);
                    if bwd_vis[v] {
                        meet = v;
                    }
                }
                idx += 1;
            }
        }

        if meet == n {
            let bwd_end = bwd_queue.len();
            while meet == n && bwd_head < bwd_end {
                let u = bwd_queue[bwd_head];
                bwd_head += 1;
                let mut idx = rev_offsets[u];
                let end_e = rev_offsets[u + 1];
                while meet == n && idx < end_e && idx < rev_edges.len() {
                    let v = rev_edges[idx];
                    if v < n && live[v] && !bwd_vis[v] {
                        bwd_vis[v] = true;
                        bwd_parent[v] = u;
                        bwd_queue.push(v);
                        if fwd_vis[v] {
                            meet = v;
                        }
                    }
                    idx += 1;
                }
            }
        }
    }

    if meet == n {
        return None;
    }

    let mut rev_prefix = Vec::new();
    let mut cur = meet;
    while cur < n && rev_prefix.len() < n {
        rev_prefix.push(cur);
        cur = fwd_parent[cur];
    }

    let mut path = Vec::new();
    let mut i = rev_prefix.len();
    while i > 0 {
        i -= 1;
        path.push(rev_prefix[i]);
    }

    cur = bwd_parent[meet];
    while cur < n && path.len() < n {
        path.push(cur);
        cur = bwd_parent[cur];
    }

    Some(path)
}

/// "Try" variant of `bidirectional_search` that returns a `Result`, using a `GraphinaNoPath` exception
/// if no path is found.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `start` - The starting node identifier.
/// * `target` - The target node identifier.
///
/// # Returns
///
/// `Ok(Vec<NodeId>)` if a path is found; otherwise, `Err(GraphinaNoPath)`.
///
/// # Example
///
/// ```rust
/// use graphina::core::types::{Graph, NodeId};
/// use graphina::traversal::try_bidirectional_search;
///
/// let mut graph = Graph::<i32, ()>::new();
/// let n1 = graph.add_node(1);
/// let n2 = graph.add_node(2);
/// let n3 = graph.add_node(3);
/// graph.add_edge(n1, n2, ());
/// graph.add_edge(n2, n3, ());
///
/// let result = try_bidirectional_search(&graph, n1, n3);
/// match result {
///     Ok(path) => println!("Bidirectional Search Path: {:?}", path),
///     Err(err) => println!("Error: {}", err),
/// }
/// ```
pub fn try_bidirectional_search<A, W, Ty>(
    graph: &BaseGraph<A, W, Ty>,
    start: NodeId,
    target: NodeId,
) -> Result<Vec<NodeId>>
where
    Ty: GraphConstructor<A, W>,
{
    // Check if start and target nodes exist in the graph
    if graph.node_attr(start).is_none() || graph.node_attr(target).is_none() {
        return Err(GraphinaError::node_not_found(
            "Start or target node not found",
        ));
    }

    bidis(graph, start, target).ok_or_else(|| {
        GraphinaError::no_path(format!(
            "No path found from {} to {}",
            start.index(),
            target.index()
        ))
    })
}

/// Helper function to obtain backward neighbors for bidirectional search.
///
/// For directed graphs, returns all nodes `u` with an edge `u -> node`.
/// For undirected graphs, returns the symmetric neighbors.
///
/// # Arguments
///
/// * `graph` - A reference to a graph that implements `BaseGraph`.
/// * `node` - The node identifier for which to retrieve backward neighbors.
fn get_backward_neighbors<A, W, Ty>(graph: &BaseGraph<A, W, Ty>, node: NodeId) -> Vec<NodeId>
where
    Ty: GraphConstructor<A, W>,
{
    // `incoming_neighbors` already returns edge sources for directed graphs and
    // symmetric neighbors for undirected ones, both via O(degree) adjacency
    // rather than an O(E) scan over the full edge list.
    graph.incoming_neighbors(node).collect()
}
#[cfg(test)]
mod tests {
    use super::*;
    use crate::core::types::Graph;

    #[test]
    fn test_dfs_deep_path_does_not_overflow_stack() {
        // A 100k-node path forces a DFS chain as deep as the graph; recursive
        // DFS overflows the test thread's stack, so traversal must be iterative.
        let mut graph = Graph::<i32, ()>::new();
        let nodes: Vec<_> = (0..100_000).map(|i| graph.add_node(i)).collect();
        for i in 0..nodes.len() - 1 {
            graph.add_edge(nodes[i], nodes[i + 1], ());
        }

        let order = dfs(&graph, nodes[0]);
        assert_eq!(order.len(), nodes.len());
        assert_eq!(order[0], nodes[0]);
        assert_eq!(order[nodes.len() - 1], nodes[nodes.len() - 1]);
    }

    #[test]
    fn test_bfs() {
        let mut graph = Graph::<i32, ()>::new();
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        graph.add_edge(n1, n2, ());
        graph.add_edge(n2, n3, ());
        let visited = bfs(&graph, n1);
        assert_eq!(visited.len(), 3);
        assert!(visited.contains(&n1));
        assert!(visited.contains(&n2));
        assert!(visited.contains(&n3));
    }
    #[test]
    fn test_dfs() {
        let mut graph = Graph::<i32, ()>::new();
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        graph.add_edge(n1, n2, ());
        graph.add_edge(n2, n3, ());
        let visited = dfs(&graph, n1);
        assert_eq!(visited.len(), 3);
        assert!(visited.contains(&n1));
        assert!(visited.contains(&n2));
        assert!(visited.contains(&n3));
    }
    #[test]
    fn test_bfs_excludes_unreachable_component() {
        // Two disconnected components: {n1, n2, n3} and {n4, n5}.
        let mut graph = Graph::<i32, ()>::new();
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        let n4 = graph.add_node(4);
        let n5 = graph.add_node(5);
        graph.add_edge(n1, n2, ());
        graph.add_edge(n2, n3, ());
        graph.add_edge(n4, n5, ());
        let order = bfs(&graph, n1);
        assert_eq!(order.len(), 3);
        assert!(order.contains(&n1) && order.contains(&n2) && order.contains(&n3));
        assert!(!order.contains(&n4) && !order.contains(&n5));
        // BFS visits the start first.
        assert_eq!(order[0], n1);
    }
    #[test]
    fn test_dfs_excludes_unreachable_component() {
        let mut graph = Graph::<i32, ()>::new();
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        let n4 = graph.add_node(4);
        graph.add_edge(n1, n2, ());
        graph.add_edge(n2, n3, ());
        // n4 isolated.
        let order = dfs(&graph, n1);
        assert_eq!(order.len(), 3);
        assert!(!order.contains(&n4));
        assert_eq!(order[0], n1);
    }
    #[test]
    fn test_bfs_missing_start_is_empty() {
        let mut graph = Graph::<i32, ()>::new();
        let n1 = graph.add_node(1);
        graph.remove_node(n1);
        assert!(bfs(&graph, n1).is_empty());
        assert!(dfs(&graph, n1).is_empty());
    }
    #[test]
    fn test_bidis() {
        let mut graph = Graph::<i32, ()>::new();
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        graph.add_edge(n1, n2, ());
        graph.add_edge(n2, n3, ());
        let path = bidis(&graph, n1, n3);
        assert!(path.is_some());
        let path = path.unwrap();
        assert_eq!(path[0], n1);
        assert_eq!(path[path.len() - 1], n3);
    }

    #[test]
    fn test_bfs_csr_edge_cases() {
        // Empty graph and out-of-bounds start.
        assert!(bfs_csr(&[0], &[], &[], 0).is_empty());
        assert!(bfs_csr(&[0, 0], &[], &[true], 2).is_empty());

        // Short offsets slice returns empty rather than panicking.
        assert!(bfs_csr(&[0], &[], &[true, true], 0).is_empty());

        // Removed start node returns empty.
        assert!(bfs_csr(&[0, 1, 1, 2], &[2, 0], &[true, false, true], 1).is_empty());
    }

    #[test]
    fn test_bfs_csr_self_loops_parallel_and_cycles() {
        // 0 -> [0, 1, 1], 1 -> [0, 1, 2], 2 -> [1]
        let offsets = [0, 3, 6, 7];
        let edges = [0, 1, 1, 0, 1, 2, 1];
        let live = [true, true, true];
        assert_eq!(bfs_csr(&offsets, &edges, &live, 0), vec![0, 1, 2]);
    }

    #[test]
    fn test_bfs_matches_bfs_csr_with_removed_nodes() {
        use crate::core::types::Digraph;

        let mut graph = Digraph::<i32, ()>::new();
        let n0 = graph.add_node(0);
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        graph.add_edge(n0, n1, ());
        graph.add_edge(n0, n2, ());
        graph.add_edge(n1, n3, ());
        graph.add_edge(n2, n3, ());
        graph.remove_node(n1);

        let bound = graph.as_petgraph().node_bound();
        let mut live = vec![false; bound];
        let mut offsets = Vec::with_capacity(bound + 1);
        offsets.push(0);
        let mut edges = Vec::new();
        for (idx, is_live) in live.iter_mut().enumerate() {
            let mut found = None;
            for node in graph.nodes() {
                if node.0.index() == idx {
                    found = Some(node.0);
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

        let expected: Vec<usize> = bfs(&graph, n0).into_iter().map(|n| n.index()).collect();
        let actual = bfs_csr(&offsets, &edges, &live, n0.index());
        assert_eq!(actual, expected);
        assert!(bfs(&graph, n1).is_empty());
    }

    #[test]
    fn test_dfs_csr_edge_cases() {
        assert!(dfs_csr(&[0], &[], &[], 0).is_empty());
        assert!(dfs_csr(&[0, 0], &[], &[true], 2).is_empty());
        assert!(dfs_csr(&[0], &[], &[true, true], 0).is_empty());
        assert!(dfs_csr(&[0, 1, 1, 2], &[2, 0], &[true, false, true], 1).is_empty());
    }

    #[test]
    fn test_dfs_csr_self_loops_parallel_and_preorder() {
        // 0 -> [0, 1, 1, 2], 1 -> [0, 3], 2 -> [], 3 -> []
        let offsets = [0, 4, 6, 6, 6];
        let edges = [0, 1, 1, 2, 0, 3];
        let live = [true, true, true, true];
        assert_eq!(dfs_csr(&offsets, &edges, &live, 0), vec![0, 1, 3, 2]);
    }

    #[test]
    fn test_dfs_matches_dfs_csr_with_removed_nodes() {
        use crate::core::types::Digraph;

        let mut graph = Digraph::<i32, ()>::new();
        let n0 = graph.add_node(0);
        let n1 = graph.add_node(1);
        let n2 = graph.add_node(2);
        let n3 = graph.add_node(3);
        let n4 = graph.add_node(4);
        graph.add_edge(n0, n1, ());
        graph.add_edge(n0, n2, ());
        graph.add_edge(n1, n3, ());
        graph.add_edge(n2, n4, ());
        graph.add_edge(n4, n0, ());
        graph.remove_node(n1);

        let bound = graph.as_petgraph().node_bound();
        let mut live = vec![false; bound];
        let mut offsets = Vec::with_capacity(bound + 1);
        offsets.push(0);
        let mut edges = Vec::new();
        for (idx, is_live) in live.iter_mut().enumerate() {
            let mut found = None;
            for node in graph.nodes() {
                if node.0.index() == idx {
                    found = Some(node.0);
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

        let expected: Vec<usize> = dfs(&graph, n0).into_iter().map(|n| n.index()).collect();
        let actual = dfs_csr(&offsets, &edges, &live, n0.index());
        assert_eq!(actual, expected);
        assert!(dfs(&graph, n1).is_empty());
    }

    #[test]
    fn test_bidis_csr_edge_cases() {
        assert_eq!(bidis_csr(&[0], &[], &[0], &[], &[], 0, 0), None);
        assert_eq!(
            bidis_csr(&[0, 0], &[], &[0, 0], &[], &[true], 0, 0),
            Some(vec![0])
        );
        assert_eq!(bidis_csr(&[0, 0], &[], &[0, 0], &[], &[false], 0, 0), None);
        assert_eq!(bidis_csr(&[0, 0], &[], &[0, 0], &[], &[true], 1, 0), None);
        assert_eq!(bidis_csr(&[0, 0], &[], &[0, 0], &[], &[true], 0, 1), None);
        assert_eq!(
            bidis_csr(&[0], &[], &[0, 0, 0], &[], &[true, true], 0, 1),
            None
        );
        assert_eq!(
            bidis_csr(&[0, 0, 0], &[], &[0], &[], &[true, true], 0, 1),
            None
        );
    }

    #[test]
    fn test_bidis_csr_directed_odd_even_and_unreachable() {
        // 0 -> 1 -> 2 -> 3 -> 4, plus isolated 5
        let offsets = [0, 1, 2, 3, 4, 4, 4];
        let edges = [1, 2, 3, 4];
        let rev_offsets = [0, 0, 1, 2, 3, 4, 4];
        let rev_edges = [0, 1, 2, 3];
        let live = [true, true, true, true, true, true];
        assert_eq!(
            bidis_csr(&offsets, &edges, &rev_offsets, &rev_edges, &live, 0, 3),
            Some(vec![0, 1, 2, 3])
        );
        assert_eq!(
            bidis_csr(&offsets, &edges, &rev_offsets, &rev_edges, &live, 0, 4),
            Some(vec![0, 1, 2, 3, 4])
        );
        assert_eq!(
            bidis_csr(&offsets, &edges, &rev_offsets, &rev_edges, &live, 4, 0),
            None
        );
        assert_eq!(
            bidis_csr(&offsets, &edges, &rev_offsets, &rev_edges, &live, 0, 5),
            None
        );
    }
}
