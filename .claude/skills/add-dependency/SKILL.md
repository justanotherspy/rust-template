---
name: add-dependency
description: Checklist for adding a crate to Cargo.toml (dependency, dev-dependency or build-dependency) - ask the maintainer first, check the crate table, maintenance, licence and features, add it with cargo add, then run just deny and just shear and record why in the commit. Use before any cargo add or Cargo.toml edit that brings in a new crate.
---

# Adding a dependency

Every dependency costs compile time, binary size and supply-chain surface,
and this template ships static release binaries for six targets. So a new
crate is the maintainer's decision, and it goes in only after these checks.

## 1. Ask first

CLAUDE.md: ask before adding **any** new dependency, dev- and
build-dependencies included, and crates from the table below too. Tell the
maintainer, briefly:

- the crate and version, and the job it does;
- why the standard library or a crate already in `Cargo.toml` will not do;
- what the checks in step 3 found (licence, maintenance, footprint);
- the alternatives you looked at.

Then wait for a yes. A dependency that only makes a test or a refactor
slightly shorter is usually a no.

## 2. Use the chosen crate for the job

The crate table in `.claude/rules/rust.md` names one crate per job (clap,
color-eyre, serde, jiff, rayon, itertools, thiserror, criterion, tempfile).
When the job is on it, use that crate and never an alternative: jiff, not
chrono; color-eyre in the application, thiserror only for errors in a
public library API; rayon, not tokio, for CPU work. `docs/rust-practices.md`
lists go-to crates for other kinds of project (reqwest, sqlx, utoipa,
command-run, leptos, dioxus).

## 3. Check the crate

- **What it is**: `cargo info <crate>` shows the licence, `rust-version`,
  repository, and every feature with its defaults.
- **Licence**: it, and everything it pulls in, must be on `deny.toml`'s
  allow-list (Apache-2.0, Apache-2.0 WITH LLVM-exception, BSD-2-Clause,
  BSD-3-Clause, ISC, MIT, Unicode-3.0, Zlib). Never add a licence to the
  list yourself; one that is missing goes back to the maintainer.
- **Maintenance**: a release within roughly the last year, more than one
  maintainer or an organisation behind it, a repository that answers
  issues, no RustSec advisory (`just deny` checks after adding, and fails
  on unmaintained or unsound crates anywhere in the graph). Treat a
  recently transferred crate, or a name one typo away from a popular one,
  as suspect.
- **Footprint**: how many crates it brings (`cargo tree -e normal -i
  <crate>` after adding, or the "Dependencies" tab on crates.io), and
  whether any are C libraries (`-sys` crates, `cc` in a build script). The
  release builds are static musl, cross-compiled macOS and native Windows
  MSVC; pure Rust keeps them simple.
- **Build-time code**: a `build.rs` or a proc macro runs on every developer
  machine and CI runner that builds the crate. For a small or unfamiliar
  crate, read them.
- **Stable Rust**: it must build on current stable (the `stable` CI job);
  this crate sets no `rust-version`, so nothing else holds it back.

## 4. Add it with the fewest features

```sh
cargo add <crate>@<version>                     # [dependencies]
cargo add --dev <crate>@<version>               # [dev-dependencies]
cargo add <crate>@<version> --no-default-features --features <a>,<b>
```

- Turn default features off when they bring in more than the code uses,
  and list only the features it needs.
- A plain version requirement (`"1.4"`, caret by default). Never `*`
  (`deny.toml` bans wildcards); an exact `=x.y.z` pin only for a reason,
  written in a comment above the line.
- crates.io only: no `git =` or `path =` dependencies outside the
  workspace, no other registry (`deny.toml` refuses them).
- Use it in the code in the same change: `just shear` fails on a declared
  dependency nothing uses.

## 5. Check the result

```sh
just deny     # advisories, licences, bans, sources (deny.toml)
just shear    # nothing declared but unused
just check    # fmt, strict clippy, tests, doctests
```

Then read `git diff Cargo.lock`: every new crate in it came with this one.
`cargo tree --duplicates` shows any second version of a crate it added
(`deny.toml` warns on those).

## 6. Record it

- If the crate is now *the* crate for a job, add it to the crate table in
  `.claude/rules/rust.md` and to the table in `docs/rust-practices.md`.
- Commit the dependency on its own (Conventional Commits, for example
  `feat(deps): add jiff for timestamps`), and say in the body why it was
  needed, why not std or an existing crate, its licence, the features
  enabled, how many crates `Cargo.lock` gained, and that the maintainer
  agreed. Renovate keeps it up to date after that.

Removing one is the reverse: delete the uses, `cargo remove <crate>`, then
`just shear` and `just deny`.
