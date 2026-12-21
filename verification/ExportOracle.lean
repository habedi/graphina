import GraphinaVerification

open GraphinaVerification

structure OracleCase where
  id : String
  directed : Bool
  csr : CsrGraph
  start : Nat
  target : Nat

private def buildCsr (n : Nat) (live : Array Bool) (adj : Array (List Nat)) : CsrGraph :=
  Id.run do
    let mut offsets : Array Nat := #[0]
    let mut edges : Array Nat := #[]
    for u in List.range n do
      let nbrs := if h : u < adj.size then adj[u] else []
      for v in nbrs do
        edges := edges.push v
      offsets := offsets.push edges.size
    return { offsets := offsets, edges := edges, live := live }

private def buildRevCsr (c : CsrGraph) : CsrGraph :=
  Id.run do
    let n := c.live.size
    let mut revAdj : Array (List Nat) := Array.replicate n []
    for u in List.range n do
      if c.liveFn u then
        for v in c.neighborsFn u do
          if h : v < revAdj.size then
            if c.liveFn v then
              revAdj := revAdj.set v (revAdj[v] ++ [u])
    return buildCsr n c.live revAdj

private def oracleCases : List OracleCase :=
  [ { id := "empty_graph"
      directed := false
      csr := buildCsr 0 #[] #[]
      start := 0
      target := 0 }
  , { id := "single_node"
      directed := false
      csr := buildCsr 1 #[true] #[[]]
      start := 0
      target := 0 }
  , { id := "missing_start_oob"
      directed := false
      csr := buildCsr 3 #[true, true, true] #[[1], [0, 2], [1]]
      start := 5
      target := 0 }
  , { id := "removed_start_node"
      directed := false
      csr := buildCsr 4 #[true, false, true, true] #[[2], [], [0, 3], [2]]
      start := 1
      target := 0 }
  , { id := "sparse_removed_middle"
      directed := false
      csr := buildCsr 5 #[true, false, true, false, true] #[[2], [], [0, 4], [], [2]]
      start := 0
      target := 4 }
  , { id := "directed_chain_from_middle"
      directed := true
      csr := buildCsr 5 #[true, true, true, true, true] #[[1], [2], [3], [4], []]
      start := 2
      target := 4 }
  , { id := "directed_cycle"
      directed := true
      csr := buildCsr 4 #[true, true, true, true] #[[1], [2], [3], [0]]
      start := 1
      target := 0 }
  , { id := "undirected_cycle"
      directed := false
      csr := buildCsr 4 #[true, true, true, true] #[[1, 3], [0, 2], [1, 3], [2, 0]]
      start := 0
      target := 2 }
  , { id := "self_loops_and_parallel_edges"
      directed := false
      csr := buildCsr 3 #[true, true, true] #[[0, 1, 1], [0, 1, 2], [1]]
      start := 0
      target := 2 }
  , { id := "disconnected_components"
      directed := false
      csr := buildCsr 6 #[true, true, true, true, true, true]
        #[[1], [0], [3, 4], [2], [2], []]
      start := 2
      target := 0 }
  , { id := "layered_diamond_directed"
      directed := true
      csr := buildCsr 6 #[true, true, true, true, true, true]
        #[[1, 2], [3, 4], [4, 5], [5], [], []]
      start := 0
      target := 5 }
  , { id := "layered_diamond_undirected"
      directed := false
      csr := buildCsr 5 #[true, true, true, true, true]
        #[[1, 2], [0, 3], [0, 3, 4], [1, 2, 4], [2, 3]]
      start := 0
      target := 4 }
  , { id := "directed_disconnected_wcc"
      directed := true
      csr := buildCsr 5 #[true, true, true, false, true]
        #[[1], [2], [], [], []]
      start := 0
      target := 4 }
  , { id := "directed_odd_shortest_path"
      directed := true
      csr := buildCsr 5 #[true, true, true, true, true]
        #[[1], [2], [3], [], []]
      start := 0
      target := 3 }
  , { id := "directed_even_shortest_path"
      directed := true
      csr := buildCsr 5 #[true, true, true, true, true]
        #[[1], [2], [3], [4], []]
      start := 0
      target := 4 }
  , { id := "directed_cycle_with_tail"
      directed := true
      csr := buildCsr 4 #[true, true, true, true]
        #[[1], [2], [0, 3], []]
      start := 0
      target := 3 }
  , { id := "directed_two_sccs_and_bridge"
      directed := true
      csr := buildCsr 7 #[true, true, true, true, true, true, false]
        #[[1], [0, 2], [3], [4], [2], [], []]
      start := 0
      target := 4 }
  , { id := "directed_overlapping_cycles_cross_edges"
      directed := true
      csr := buildCsr 7 #[true, true, true, true, true, true, true]
        #[[0, 1], [2, 3], [0, 5], [4], [3, 5], [6], [5]]
      start := 0
      target := 6 }
  ]

private def jsonBool (b : Bool) : String :=
  if b then "true" else "false"

private def jsonString (s : String) : String :=
  "\"" ++ s ++ "\""

private def jsonNatList (xs : List Nat) : String :=
  "[" ++ String.intercalate ", " (xs.map toString) ++ "]"

private def jsonBoolList (xs : List Bool) : String :=
  "[" ++ String.intercalate ", " (xs.map jsonBool) ++ "]"

private def jsonNatListList (xss : List (List Nat)) : String :=
  "[" ++ String.intercalate ", " (xss.map jsonNatList) ++ "]"

private def jsonOptNatList (oxs : Option (List Nat)) : String :=
  match oxs with
  | none => "null"
  | some xs => jsonNatList xs

private def renderCase (c : OracleCase) : String :=
  let revCsr := buildRevCsr c.csr
  let bfsOrder := bfsCsr c.csr c.start
  let dfsOrder := dfsCsr c.csr c.start
  let bidisPath := bidisCsr c.csr revCsr c.start c.target
  let wcc := weaklyConnectedComponentsCsr c.csr revCsr
  let scc := stronglyConnectedComponentsCsr c.csr revCsr
  let ccField :=
    if c.directed then
      "null"
    else
      jsonNatListList (connectedComponents c.csr.toGraph)
  String.intercalate "\n"
    [ "    {"
    , s!"      \"id\": {jsonString c.id},"
    , s!"      \"directed\": {jsonBool c.directed},"
    , s!"      \"node_bound\": {c.csr.live.size},"
    , s!"      \"live\": {jsonBoolList c.csr.live.toList},"
    , s!"      \"offsets\": {jsonNatList c.csr.offsets.toList},"
    , s!"      \"edges\": {jsonNatList c.csr.edges.toList},"
    , s!"      \"rev_offsets\": {jsonNatList revCsr.offsets.toList},"
    , s!"      \"rev_edges\": {jsonNatList revCsr.edges.toList},"
    , s!"      \"start\": {c.start},"
    , s!"      \"target\": {c.target},"
    , s!"      \"bfs_order\": {jsonNatList bfsOrder},"
    , s!"      \"dfs_order\": {jsonNatList dfsOrder},"
    , s!"      \"bidis_path\": {jsonOptNatList bidisPath},"
    , s!"      \"connected_components\": {ccField},"
    , s!"      \"weakly_connected_components\": {jsonNatListList wcc},"
    , s!"      \"strongly_connected_components\": {jsonNatListList scc}"
    , "    }"
    ]

def main : IO Unit := do
  let renderedCases := String.intercalate ",\n" (oracleCases.map renderCase)
  IO.println "{"
  IO.println "  \"cases\": ["
  IO.println renderedCases
  IO.println "  ]"
  IO.println "}"
