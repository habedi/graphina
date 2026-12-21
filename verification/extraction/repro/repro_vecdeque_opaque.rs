//! Minimal reproducer showing that `std::collections::VecDeque` has no
//! built-in Aeneas Lean model and emits unknown external definitions.
//!
//! Run inside `nix develop .#extraction`:
//!   charon rustc --preset=aeneas --dest-file /tmp/repro_vecdeque.llbc -- --crate-type lib verification/extraction/repro/repro_vecdeque_opaque.rs
//!   aeneas -backend lean /tmp/repro_vecdeque.llbc -dest /tmp/repro_vecdeque_lean -namespace ReproVecDeque -no-progress-bar
//!
//! Expected result with Aeneas `1dc8ad3`: succeeds with a warning that the
//! crate contains extracted external, unknown definitions (`VecDeque`).

use std::collections::VecDeque;

pub fn vecdeque_loop(n: usize) -> Vec<usize> {
    let mut order = Vec::new();
    let mut queue = VecDeque::new();
    queue.push_back(0usize);
    while let Some(u) = queue.pop_front() {
        order.push(u);
        if u + 1 < n {
            queue.push_back(u + 1);
        }
    }
    order
}
