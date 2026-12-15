---
paths:
  - "src/**"
  - "tests/**"
  - "benches/**"
  - "Cargo.toml"
  - "clippy.toml"
  - "rustfmt.toml"
  - "deny.toml"
---

# Rust code: strict lints, never panic

`Cargo.toml` denies `clippy::pedantic`, `clippy::nursery` and every panic
path (`unwrap_used`, `expect_used`, `indexing_slicing`,
`arithmetic_side_effects`, `unreachable`, `unimplemented`,
`unchecked_time_subtraction`, `todo`, `string_slice`, `panic_in_result_fn`,
`panic`, `exit`, `as_conversions`), plus `dbg_macro`, `print_stdout` and
`print_stderr`. `unsafe_code` is forbidden. `clippy.toml` allows
unwrap/expect/panic/indexing in unit tests only. `just clippy` runs the
whole set over every target with warnings as errors.

- Never `unwrap()`/`expect()` outside `#[cfg(test)]`: use `?`, `unwrap_or`,
  `map_or`, `ok_or_else`, `let ... else`.
- Never index: `v[i]` becomes `v.get(i)`; never slice a string by byte
  range.
- Never `as`: `u32::from(x)`, `usize::try_from(x)?`, `f64::from(x)`.
- Arithmetic on non-constant operands is `checked_*`, `saturating_*` or
  `wrapping_*`.
- Output goes through a `&mut impl Write` handed down from `main`, never
  `println!`, so every command is testable in-process (see `cli::run`).
- `main` returns `color_eyre::Result<ExitCode>`; errors carry context
  (`.wrap_err(...)`). A usage error exits 2 (clap's convention).
- `#[allow(clippy::...)]` only on the item that needs it, with a one-line
  justification comment above it, never crate-wide. Integration tests under
  `tests/` are not `#[cfg(test)]`, so they carry a crate-level
  `#![allow(...)]` with that comment.
- Prefer combinators and data-in/data-out functions; keep I/O at the edge
  (`main.rs`, `cli.rs`) and logic in pure modules. Iterator pipelines over
  index loops: they satisfy `indexing_slicing` by construction and become
  parallel with rayon's `.par_iter()`.
- Parse, don't validate: clap turns arguments into typed values in
  `cli.rs`; the logic below never re-checks strings.
- When a value has states with different valid operations, encode the
  state in the type (typestate: a `PhantomData<S>` parameter, one `impl`
  per state, transitions consume `self`) instead of checking at run time.
- Bounds inline when short; a `where` clause when there are several or
  they name associated types.
- No `#![feature(...)]`: nightly is for rustfmt's unstable options and
  clippy's newest lints, not for the code, so `cargo install --git` and the
  `stable` CI job keep working. Changing that is the user's decision.
- Do not loosen `[lints]` in `Cargo.toml`, `clippy.toml`, the release
  profile (`panic = "abort"`, `overflow-checks = true`) or `rustfmt.toml` to
  make code pass; fix the code, or ask.
- Rationale and sources for all of the above: `docs/rust-practices.md`.

## Comments and documentation

- Every file has a `//!` module doc saying what it owns; every `pub` item a
  `///` doc (`missing_docs` enforces it). Docs say *what* and *why*, follow
  rustdoc conventions (`# Errors`, `# Panics`, intra-doc links), and keep the
  first paragraph short (clippy checks it). `just docs` builds them with
  warnings as errors.
- Inline `//` comments are for the non-obvious only: an invariant, a
  workaround, a subtle ordering. No narration, no "changed X" notes, no
  commented-out code.

## Crates

The chosen crate for each job; do not add an alternative, and **ask before
adding any new dependency** (the `add-dependency` skill walks the checks).

| crate | job |
|---|---|
| clap (derive, env) | argument parsing |
| color-eyre | error type (`Result`, `eyre!`, `.wrap_err()`) and error reports; installed once in `main` |
| serde + serde_json / toml | JSON / TOML, when needed |
| jiff | date and time, when needed (not chrono) |
| rayon | data parallelism, when needed (not tokio for CPU work) |
| itertools | iterator adaptors beyond std, when needed |
| thiserror | typed errors in a public library API, when needed (applications stay on color-eyre) |
| criterion (dev) | benchmarks in `benches/`, each a `[[bench]]` with `harness = false` |
| tempfile (dev) | temporary directories in tests |

`docs/rust-practices.md` lists the go-to crates for other kinds of project
(reqwest, sqlx, utoipa, command-run, leptos, dioxus); they are still new
dependencies, so ask first. `just shear` (cargo-shear, also in CI) fails on
a declared dependency no code uses.

`just deny` (`cargo deny check`) enforces licences (`deny.toml`'s
allow-list), RustSec advisories (unmaintained and unsound crates anywhere in
the graph, yanked versions), no wildcard version requirements, and
crates.io as the only source: no git dependencies, no other registry. A new
licence goes on the list deliberately, with the user's agreement; an
advisory is ignored only with its id, a reason and an expiry. `Cargo.lock`
is committed and every build uses `--locked`.

`Cargo.toml` has no `rust-version` on purpose: MSRV-aware resolution would
hold dependency updates back in a nightly-first template, and the `stable`
CI job proves the code builds on stable.
