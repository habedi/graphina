//! Minimal reproducer for the Aeneas arrow-type translation failure
//! observed on `BaseGraph::neighbors` (`src/core/types.rs`).
//!
//! Run inside `nix develop .#extraction`:
//!   charon rustc --preset=aeneas --dest-file /tmp/repro_arrow.llbc -- --crate-type lib verification/extraction/repro/repro_arrow_iterator.rs
//!   aeneas -backend lean /tmp/repro_arrow.llbc -dest /tmp/repro_arrow_lean -namespace ReproArrow -no-progress-bar
//!
//! Expected result with Aeneas `1dc8ad3`: fails in `SymbolicToPureTypes.translate_fun_sigs`
//! on `core::iter::traits::iterator::Iterator` (unsupported arrow/fn-item signature).

pub struct NodeId(pub usize);

impl NodeId {
    pub fn new(x: usize) -> Self {
        NodeId(x)
    }
}

pub fn mapped_neighbors(xs: &[usize]) -> impl Iterator<Item = NodeId> + '_ {
    xs.iter().copied().map(NodeId::new)
}
