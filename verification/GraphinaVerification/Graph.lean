module

public import Mathlib.Combinatorics.SimpleGraph.Connectivity.Connected

@[expose] public section

namespace GraphinaVerification

/--
Graph model matching Graphina's `BaseGraph` invariants:
- `nodeBound` is the upper bound on live node indices (modeling `StableGraph::node_bound()`).
- `live u` indicates whether node index `u` is currently present (not removed).
- `neighbors u` gives the ordered adjacency list of node `u`.
-/
structure Graph where
  nodeBound : Nat
  live : Nat → Bool
  neighbors : Nat → List Nat

namespace Graph

/--
A graph is well-formed when all live nodes are below `nodeBound` and all neighbors
of live nodes are also live.
-/
def WellFormed (g : Graph) : Prop :=
  (∀ u, g.live u = true → u < g.nodeBound) ∧
    (∀ u v, g.live u = true → v ∈ g.neighbors u → g.live v = true)

/-- Symmetry of adjacency on live nodes (models undirected graphs). -/
def Symmetric (g : Graph) : Prop :=
  ∀ u v, g.live u = true → v ∈ g.neighbors u → u ∈ g.neighbors v

/-- Absence of self-loops. -/
def Loopless (g : Graph) : Prop :=
  ∀ u, u ∉ g.neighbors u

/-- Directed adjacency edge between two live nodes. -/
def Edge (g : Graph) (u v : Nat) : Prop :=
  g.live u = true ∧ v ∈ g.neighbors u ∧ g.live v = true

/-- `ReachableIn g k u v` means `v` is reachable from `u` in `k` directed steps. -/
inductive ReachableIn (g : Graph) : Nat → Nat → Nat → Prop where
  | zero {u : Nat} (hu : g.live u = true) : ReachableIn g 0 u u
  | step {k u w v : Nat} (h : ReachableIn g k u w) (he : g.Edge w v) :
      ReachableIn g (k + 1) u v

/-- `Reachable g u v` means `v` is reachable from `u` in some finite number of steps. -/
def Reachable (g : Graph) (u v : Nat) : Prop :=
  ∃ k, g.ReachableIn k u v

/-- `MinDist g u v d` means `d` is the minimum number of steps from `u` to `v`. -/
def MinDist (g : Graph) (u v d : Nat) : Prop :=
  g.ReachableIn d u v ∧ ∀ k, k < d → ¬ g.ReachableIn k u v

theorem ReachableIn.live_left {g : Graph} {k u v : Nat} (h : g.ReachableIn k u v) :
    g.live u = true := by
  induction h with
  | zero hu => exact hu
  | step _ _ ih => exact ih

theorem ReachableIn.live_right {g : Graph} {k u v : Nat} (h : g.ReachableIn k u v) :
    g.live v = true := by
  cases h with
  | zero hu => exact hu
  | step _ he => exact he.2.2

theorem ReachableIn.trans {g : Graph} {k₁ k₂ u w v : Nat}
    (h₁ : g.ReachableIn k₁ u w) (h₂ : g.ReachableIn k₂ w v) :
    g.ReachableIn (k₁ + k₂) u v := by
  induction h₂ with
  | zero _ => simpa using h₁
  | step _ he ih =>
      simpa [Nat.add_assoc] using ReachableIn.step (ih h₁) he

theorem Reachable.refl {g : Graph} {u : Nat} (hu : g.live u = true) :
    g.Reachable u u :=
  ⟨0, ReachableIn.zero hu⟩

theorem Reachable.step {g : Graph} {u w v : Nat}
    (h : g.Reachable u w) (he : g.Edge w v) :
    g.Reachable u v := by
  rcases h with ⟨k, hk⟩
  exact ⟨k + 1, ReachableIn.step hk he⟩

theorem Reachable.trans {g : Graph} {u w v : Nat}
    (h₁ : g.Reachable u w) (h₂ : g.Reachable w v) :
    g.Reachable u v := by
  rcases h₁ with ⟨k₁, hk₁⟩
  rcases h₂ with ⟨k₂, hk₂⟩
  exact ⟨k₁ + k₂, ReachableIn.trans hk₁ hk₂⟩

theorem Reachable.live_left {g : Graph} {u v : Nat} (h : g.Reachable u v) :
    g.live u = true := by
  rcases h with ⟨_, hk⟩
  exact hk.live_left

theorem Reachable.live_right {g : Graph} {u v : Nat} (h : g.Reachable u v) :
    g.live v = true := by
  rcases h with ⟨_, hk⟩
  exact hk.live_right

theorem ReachableIn.symm {g : Graph} (hsym : g.Symmetric) {k u v : Nat}
    (h : g.ReachableIn k u v) : g.ReachableIn k v u := by
  induction h with
  | zero hu => exact ReachableIn.zero hu
  | step hprev he ih =>
      have hedge : g.Edge _ _ := ⟨he.2.2, hsym _ _ he.1 he.2.1, he.1⟩
      have h1 : g.ReachableIn 1 _ _ := ReachableIn.step (ReachableIn.zero he.2.2) hedge
      simpa [Nat.add_comm] using ReachableIn.trans h1 ih

theorem Reachable.symm {g : Graph} (hsym : g.Symmetric) {u v : Nat}
    (h : g.Reachable u v) : g.Reachable v u := by
  rcases h with ⟨k, hk⟩
  exact ⟨k, hk.symm hsym⟩

theorem MinDist.unique {g : Graph} {u v d₁ d₂ : Nat}
    (h₁ : g.MinDist u v d₁) (h₂ : g.MinDist u v d₂) : d₁ = d₂ := by
  rcases Nat.lt_trichotomy d₁ d₂ with hlt | heq | hgt
  · exact absurd h₁.1 (h₂.2 d₁ hlt)
  · exact heq
  · exact absurd h₂.1 (h₁.2 d₂ hgt)

/-- `gRev` is the transpose (reverse-edge graph) of `g`. -/
def IsTranspose (g gRev : Graph) : Prop :=
  gRev.nodeBound = g.nodeBound ∧
    (∀ u, gRev.live u = g.live u) ∧
    (∀ u v, gRev.Edge v u ↔ g.Edge u v)

theorem IsTranspose.reachableIn_iff {g gRev : Graph} (ht : g.IsTranspose gRev) :
    ∀ {k u v}, gRev.ReachableIn k v u ↔ g.ReachableIn k u v := by
  intro k
  induction k with
  | zero =>
      intro u v
      constructor
      · intro h
        cases h with
        | zero hv => exact ReachableIn.zero (ht.2.1 _ ▸ hv)
      · intro h
        cases h with
        | zero hu => exact ReachableIn.zero ((ht.2.1 _).symm ▸ hu)
  | succ k ih =>
      intro u v
      constructor
      · intro h
        cases h with
        | step hprev he =>
            rename_i w
            have he' : g.Edge u w := (ht.2.2 u w).mp he
            have h1 : g.ReachableIn 1 u w := ReachableIn.step (ReachableIn.zero he'.1) he'
            simpa [Nat.add_comm] using ReachableIn.trans h1 (ih.mp hprev)
      · intro h
        cases h with
        | step hprev he =>
            rename_i w
            have he' : gRev.Edge v w := (ht.2.2 w v).mpr he
            have h1 : gRev.ReachableIn 1 v w := ReachableIn.step (ReachableIn.zero he'.1) he'
            simpa [Nat.add_comm] using ReachableIn.trans h1 (ih.mpr hprev)

theorem IsTranspose.reachable_iff {g gRev : Graph} (ht : g.IsTranspose gRev) :
    ∀ {u v}, gRev.Reachable v u ↔ g.Reachable u v := by
  intro u v
  constructor
  · rintro ⟨k, hk⟩; exact ⟨k, (ht.reachableIn_iff).mp hk⟩
  · rintro ⟨k, hk⟩; exact ⟨k, (ht.reachableIn_iff).mpr hk⟩

theorem IsTranspose.minDist_iff {g gRev : Graph} (ht : g.IsTranspose gRev) :
    ∀ {u v d}, gRev.MinDist v u d ↔ g.MinDist u v d := by
  intro u v d
  constructor
  · rintro ⟨h1, h2⟩
    exact ⟨(ht.reachableIn_iff).mp h1, fun d' hd' hr => h2 d' hd' ((ht.reachableIn_iff).mpr hr)⟩
  · rintro ⟨h1, h2⟩
    exact ⟨(ht.reachableIn_iff).mpr h1, fun d' hd' hr => h2 d' hd' ((ht.reachableIn_iff).mp hr)⟩

/-- Symmetrize `g` by concatenating outgoing (`g.neighbors`) and incoming (`gRev.neighbors`) edges. -/
def symmetrize (g gRev : Graph) : Graph where
  nodeBound := g.nodeBound
  live := g.live
  neighbors := fun u => g.neighbors u ++ gRev.neighbors u

theorem symmetrize_wellFormed {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    (g.symmetrize gRev).WellFormed := by
  constructor
  · exact hwf.1
  · intro u v hu hv
    simp only [symmetrize, List.mem_append] at hv
    rcases hv with hg | hgrev
    · exact hwf.2 u v hu hg
    · have hu' : gRev.live u = true := (ht.2.1 u).symm ▸ hu
      exact ht.2.1 v ▸ hwfRev.2 u v hu' hgrev

theorem symmetrize_symmetric {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    (g.symmetrize gRev).Symmetric := by
  intro u v hu hmem
  simp only [symmetrize, List.mem_append] at hmem ⊢
  rcases hmem with hg | hgrev
  · right
    have hv : g.live v = true := hwf.2 u v hu hg
    have he : gRev.Edge v u := (ht.2.2 u v).mpr ⟨hu, hg, hv⟩
    exact he.2.1
  · left
    have hu' : gRev.live u = true := (ht.2.1 u).symm ▸ hu
    have hv' : gRev.live v = true := hwfRev.2 u v hu' hgrev
    have he : g.Edge v u := (ht.2.2 v u).mp ⟨hu', hgrev, hv'⟩
    exact he.2.1

theorem symmetrize_edge_iff {g gRev : Graph} (ht : g.IsTranspose gRev) :
    ∀ u v, (g.symmetrize gRev).Edge u v ↔ g.Edge u v ∨ g.Edge v u := by
  intro u v
  constructor
  · rintro ⟨hu, hmem, hv⟩
    simp only [symmetrize, List.mem_append] at hmem
    rcases hmem with hg | hgrev
    · exact Or.inl ⟨hu, hg, hv⟩
    · right
      have hu' : gRev.live u = true := (ht.2.1 u).symm ▸ hu
      have hv' : gRev.live v = true := (ht.2.1 v).symm ▸ hv
      exact (ht.2.2 v u).mp ⟨hu', hgrev, hv'⟩
  · rintro (⟨hu, hg, hv⟩ | he)
    · exact ⟨hu, List.mem_append.mpr (Or.inl hg), hv⟩
    · have he' : gRev.Edge u v := (ht.2.2 v u).mpr he
      exact ⟨ht.2.1 u ▸ he'.1, List.mem_append.mpr (Or.inr he'.2.1), ht.2.1 v ▸ he'.2.2⟩

/-- Valid vertex path in `g`: non-empty list of live vertices with consecutive directed edges. -/
def ValidPath (g : Graph) : List Nat → Prop
  | [] => False
  | [u] => g.live u = true
  | u :: v :: rest => g.Edge u v ∧ g.ValidPath (v :: rest)

theorem ValidPath.ne_nil {g : Graph} {p : List Nat} (hp : g.ValidPath p) : p ≠ [] := by
  intro h; subst h; exact hp

theorem ValidPath.live_of_mem {g : Graph} {p : List Nat} (hp : g.ValidPath p) :
    ∀ x ∈ p, g.live x = true := by
  match p with
  | [] => exact False.elim hp
  | [u] =>
      intro x hx
      simp only [List.mem_singleton] at hx
      subst hx; exact hp
  | u :: v :: rest =>
      intro x hx
      rcases List.mem_cons.mp hx with rfl | hrest
      · exact hp.1.1
      · exact ValidPath.live_of_mem hp.2 x hrest

theorem ValidPath.reachableIn {g : Graph} {p : List Nat} (hp : g.ValidPath p) :
    ∀ {u v}, p.head? = some u → p.getLast? = some v → g.ReachableIn (p.length - 1) u v := by
  match p with
  | [] => intro _ _ _ _; exact False.elim hp
  | [w] =>
      intro u v hu hv
      simp only [List.head?_cons, Option.some.injEq] at hu
      simp only [List.getLast?_singleton, Option.some.injEq] at hv
      subst hu hv
      simpa using ReachableIn.zero hp
  | a :: b :: rest =>
      intro u v hu hv
      simp only [List.head?_cons, Option.some.injEq] at hu
      subst hu
      have hlast : (b :: rest).getLast? = some v := by
        simpa [List.getLast?_cons_cons] using hv
      have hrec := ValidPath.reachableIn hp.2 rfl hlast
      have h1 : g.ReachableIn 1 a b := ReachableIn.step (ReachableIn.zero hp.1.1) hp.1
      have hlen : (a :: b :: rest).length - 1 = 1 + ((b :: rest).length - 1) := by
        simp [Nat.add_comm]
      rw [hlen]
      exact ReachableIn.trans h1 hrec

theorem ValidPath.append_at {g : Graph} {p₁ p₂ : List Nat} {m : Nat}
    (hp₁ : g.ValidPath p₁) (hp₂ : g.ValidPath p₂)
    (hlast : p₁.getLast? = some m) (hhead : p₂.head? = some m) :
    g.ValidPath (p₁ ++ p₂.tail) := by
  match p₁ with
  | [] => exact False.elim hp₁
  | [a] =>
      simp only [List.getLast?_singleton, Option.some.injEq] at hlast
      subst hlast
      cases p₂ with
      | nil => simp at hhead
      | cons b rest =>
          simp only [List.head?_cons, Option.some.injEq] at hhead
          subst hhead
          simpa using hp₂
  | a :: b :: rest =>
      have hlast' : (b :: rest).getLast? = some m := by
        simpa [List.getLast?_cons_cons] using hlast
      have hrec := ValidPath.append_at hp₁.2 hp₂ hlast' hhead
      have hne : b :: (rest ++ p₂.tail) ≠ [] := List.cons_ne_nil _ _
      cases h : b :: (rest ++ p₂.tail) with
      | nil => contradiction
      | cons c cs =>
          simp only [List.cons_append]
          exact ⟨hp₁.1, hrec⟩

theorem ValidPath.reverse_of_transpose {g gRev : Graph} (ht : g.IsTranspose gRev) :
    ∀ {p : List Nat}, gRev.ValidPath p → g.ValidPath p.reverse := by
  intro p
  induction p with
  | nil => intro h; exact False.elim h
  | cons a rest ih =>
      intro hp
      cases rest with
      | nil =>
          simp only [ValidPath] at hp
          simpa [ValidPath] using (ht.2.1 a ▸ hp)
      | cons b rest' =>
          have hp_edge : g.Edge b a := (ht.2.2 b a).mp hp.1
          have hrev_tail : g.ValidPath (b :: rest').reverse := ih hp.2
          have hlast_tail : (b :: rest').reverse.getLast? = some b := by
            simp [List.getLast?_reverse]
          have hsingle : g.ValidPath [b, a] := ⟨hp_edge, hp_edge.2.2⟩
          have hglue := ValidPath.append_at hrev_tail hsingle hlast_tail rfl
          simpa [List.reverse_cons] using hglue

/-- Bridge to mathlib's `SimpleGraph` on live vertices when `g` is symmetric and loopless. -/
def toSimpleGraph (g : Graph) (hsym : g.Symmetric) (hloop : g.Loopless) :
    SimpleGraph { u : Nat // g.live u = true } where
  Adj u v := v.1 ∈ g.neighbors u.1
  symm := ⟨fun u v huv => hsym u.1 v.1 u.2 huv⟩
  loopless := ⟨fun u hu => hloop u.1 hu⟩

private theorem walk_to_reachable {g : Graph} (hsym : g.Symmetric) (hloop : g.Loopless)
    {a b : { u : Nat // g.live u = true }}
    (w : (g.toSimpleGraph hsym hloop).Walk a b) : g.Reachable a.1 b.1 := by
  induction w with
  | @nil x => exact Reachable.refl x.2
  | @cons x y _ hadj _ ih =>
      have hxy : g.Edge x.1 y.1 := ⟨x.2, hadj, y.2⟩
      exact Reachable.trans (Reachable.step (Reachable.refl x.2) hxy) ih

private theorem reachableIn_to_simpleGraph {g : Graph} (hsym : g.Symmetric) (hloop : g.Loopless)
    {k u v : Nat} (hk : g.ReachableIn k u v) (hu : g.live u = true) :
    (g.toSimpleGraph hsym hloop).Reachable ⟨u, hu⟩ ⟨v, hk.live_right⟩ := by
  induction hk with
  | zero _ => exact SimpleGraph.Reachable.refl _
  | @step _ x w y hprev he ih =>
      have ih' := ih hu
      have hadj : (g.toSimpleGraph hsym hloop).Adj ⟨w, hprev.live_right⟩ ⟨y, he.2.2⟩ := he.2.1
      exact ih'.trans (SimpleGraph.Adj.reachable hadj)

theorem toSimpleGraph_reachable_iff {g : Graph} (hsym : g.Symmetric) (hloop : g.Loopless)
    {u v : Nat} (hu : g.live u = true) (hv : g.live v = true) :
    (g.toSimpleGraph hsym hloop).Reachable ⟨u, hu⟩ ⟨v, hv⟩ ↔ g.Reachable u v := by
  constructor
  · rintro ⟨w⟩
    exact walk_to_reachable hsym hloop w
  · rintro ⟨k, hk⟩
    exact reachableIn_to_simpleGraph hsym hloop hk hu

end Graph

/-- Helper to slice `xs[lo..hi]` safely as a `List Nat`. -/
def sliceListAux (xs : Array Nat) (lo : Nat) : Nat → List Nat
  | 0 => []
  | k + 1 =>
      if h : lo < xs.size then
        xs[lo] :: sliceListAux xs (lo + 1) k
      else
        []

/-- Slice `xs[lo..hi]` as a `List Nat`. -/
def sliceList (xs : Array Nat) (lo hi : Nat) : List Nat :=
  sliceListAux xs lo (hi - lo)

theorem mem_sliceListAux {xs : Array Nat} {lo k v : Nat} :
    v ∈ sliceListAux xs lo k →
      ∃ idx, lo ≤ idx ∧ idx < lo + k ∧ ∃ (hsz : idx < xs.size), xs[idx] = v := by
  induction k generalizing lo with
  | zero =>
      intro h
      simp [sliceListAux] at h
  | succ k ih =>
      intro h
      simp only [sliceListAux] at h
      split at h
      · rename_i hlt
        rcases List.mem_cons.mp h with rfl | hmem
        · exact ⟨lo, Nat.le_refl lo, Nat.lt_add_of_pos_right (Nat.succ_pos k), hlt, rfl⟩
        · rcases ih hmem with ⟨idx, hle, hlt', hsz, heq⟩
          refine ⟨idx, Nat.le_trans (Nat.le_succ lo) hle, ?_, hsz, heq⟩
          omega
      · simp at h

theorem mem_sliceList {xs : Array Nat} {lo hi v : Nat} :
    v ∈ sliceList xs lo hi →
      ∃ idx, lo ≤ idx ∧ idx < hi ∧ ∃ (hsz : idx < xs.size), xs[idx] = v := by
  intro h
  rcases mem_sliceListAux h with ⟨idx, hle, hlt, hsz, heq⟩
  refine ⟨idx, hle, ?_, hsz, heq⟩
  omega

/--
CSR (Compressed Sparse Row) graph representation matching `bfs_csr` in Rust:
- `offsets` has length `live.size + 1`
- `edges` holds concatenated adjacency lists
- `live` indicates which node indices are active
-/
structure CsrGraph where
  offsets : Array Nat
  edges : Array Nat
  live : Array Bool

namespace CsrGraph

/-- Live predicate of a `CsrGraph`. -/
def liveFn (c : CsrGraph) (u : Nat) : Bool :=
  if h : u < c.live.size then c.live[u] else false

/-- Neighbor list of node `u` in a `CsrGraph`. -/
def neighborsFn (c : CsrGraph) (u : Nat) : List Nat :=
  if h : u + 1 < c.offsets.size then
    sliceList c.edges c.offsets[u] c.offsets[u + 1]
  else
    []

/-- Interpret a `CsrGraph` as a `Graph`. -/
def toGraph (c : CsrGraph) : Graph where
  nodeBound := c.live.size
  live := c.liveFn
  neighbors := c.neighborsFn

/-- Well-formedness of a `CsrGraph`. -/
def WellFormed (c : CsrGraph) : Prop :=
  c.offsets.size = c.live.size + 1 ∧
    (∀ i, i + 1 < c.offsets.size → c.offsets[i]! ≤ c.offsets[i + 1]!) ∧
    (∀ i, i < c.offsets.size → c.offsets[i]! ≤ c.edges.size) ∧
    (∀ i, i < c.edges.size → c.edges[i]! < c.live.size) ∧
    (∀ u idx, u < c.live.size → c.liveFn u = true →
      c.offsets[u]! ≤ idx → idx < c.offsets[u + 1]! → idx < c.edges.size →
      c.liveFn (c.edges[idx]!) = true)

theorem toGraph_wellFormed {c : CsrGraph} (hc : c.WellFormed) : c.toGraph.WellFormed := by
  rcases hc with ⟨hoff_sz, _, _, _, hedge_live⟩
  constructor
  · intro u hu
    simp only [toGraph, liveFn] at hu
    split at hu
    · assumption
    · contradiction
  · intro u v hu hv
    simp only [toGraph, liveFn] at hu
    split at hu
    · rename_i hu_lt
      simp only [toGraph, neighborsFn] at hv
      have hu1 : u + 1 < c.offsets.size := by omega
      simp only [hu1, ↓reduceDIte] at hv
      rcases mem_sliceList hv with ⟨idx, hlo, hhi, hsz, hveq⟩
      subst hveq
      have ho_u : u < c.offsets.size := by omega
      have hlo' : c.offsets[u]! ≤ idx := by
        simpa [getElem!_pos c.offsets u ho_u] using hlo
      have hhi' : idx < c.offsets[u + 1]! := by
        simpa [getElem!_pos c.offsets (u + 1) hu1] using hhi
      have hu_live : c.liveFn u = true := by
        simp [liveFn, hu_lt, hu]
      have hlive := hedge_live u idx hu_lt hu_live hlo' hhi' hsz
      simpa [toGraph, getElem!_pos c.edges idx hsz] using hlive
    · contradiction

end CsrGraph

end GraphinaVerification

end
