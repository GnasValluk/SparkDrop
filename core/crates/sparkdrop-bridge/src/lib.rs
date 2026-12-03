//! Flutter bridge entry point.
//!
//! The generated module is the only place that needs `unsafe`; the handwritten
//! API stays inside the workspace lint policy.

#[allow(unsafe_code, unreachable_pub)]
mod frb_generated;

pub mod api;
