module

public import GraphinaVerification.ConnectedComponents

@[expose] public section

namespace GraphinaVerification

open Graph

/-- Executable weakly connected components on `(g, gRev)` via `connectedComponents (g.symmetrize gRev)`. -/
def weaklyConnectedComponents (g gRev : Graph) : List (List Nat) :=
  connectedComponents (g.symmetrize gRev)

/-- Executable weakly connected components on a CSR graph and its transpose CSR graph. -/
def weaklyConnectedComponentsCsr (c cRev : CsrGraph) : List (List Nat) :=
  weaklyConnectedComponents c.toGraph cRev.toGraph

/-- Every weakly connected component is non-empty. -/
theorem weaklyConnectedComponents_nonempty {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ c ∈ weaklyConnectedComponents g gRev, c ≠ [] :=
  connectedComponents_nonempty (symmetrize_wellFormed hwf hwfRev ht)
    (symmetrize_symmetric hwf hwfRev ht)

/-- Every weakly connected component has no duplicate nodes. -/
theorem weaklyConnectedComponents_nodup {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ c ∈ weaklyConnectedComponents g gRev, c.Nodup :=
  connectedComponents_nodup (symmetrize_wellFormed hwf hwfRev ht)
    (symmetrize_symmetric hwf hwfRev ht)

/-- Distinct weakly connected components are pairwise disjoint. -/
theorem weaklyConnectedComponents_disjoint {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    (weaklyConnectedComponents g gRev).Pairwise (fun c₁ c₂ => ∀ x, x ∈ c₁ → x ∉ c₂) :=
  connectedComponents_disjoint (symmetrize_wellFormed hwf hwfRev ht)
    (symmetrize_symmetric hwf hwfRev ht)

/-- `weaklyConnectedComponents g gRev` covers every live node and contains only live nodes. -/
theorem weaklyConnectedComponents_cover {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ u, g.live u = true ↔ ∃ c ∈ weaklyConnectedComponents g gRev, u ∈ c :=
  connectedComponents_cover (symmetrize_wellFormed hwf hwfRev ht)
    (symmetrize_symmetric hwf hwfRev ht)

/--
Two nodes belong to the same weakly connected component if and only if
they are reachable from each other in `g.symmetrize gRev`.
-/
theorem weaklyConnectedComponents_same_iff_weakly_reachable {g gRev : Graph}
    (hwf : g.WellFormed) (hwfRev : gRev.WellFormed) (ht : g.IsTranspose gRev) :
    ∀ c ∈ weaklyConnectedComponents g gRev, ∀ u ∈ c, ∀ v,
      v ∈ c ↔ (g.symmetrize gRev).Reachable u v :=
  connectedComponents_same_iff_reachable (symmetrize_wellFormed hwf hwfRev ht)
    (symmetrize_symmetric hwf hwfRev ht)

end GraphinaVerification

end