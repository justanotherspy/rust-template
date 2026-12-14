# Contributing

Thanks for helping. This page is the workflow for a change, from a fresh
machine to a merged pull request. Everyone taking part agrees to the
[Code of Conduct](CODE_OF_CONDUCT.md).

## Setting up

One command installs the toolchain and tools, and running it again updates
them:

| where | command |
| --- | --- |
| macOS, Linux, WSL | `scripts/setup.sh` |
| native Windows | `powershell -ExecutionPolicy Bypass -File scripts\setup.ps1` |
| devcontainer, Codespaces, Claude Code on the web | runs on its own |

After the first run, `just setup` does the same, and `just setup --all`
(`just setup -All` on Windows) adds the tools `just ci` needs.
`just doctor` lists what is installed and exits 1 while a tool that
`just check` or `just ci` needs is missing.
[docs/dev-station.md](docs/dev-station.md) covers each platform in detail,
Dev Drive and WSL included.

```sh
just check   # fmt --check, strict clippy, tests and doctests: run before every commit
just ci      # everything the Linux CI job runs: run before opening a pull request
just hooks   # optional: git runs fmt --check + clippy before every commit
just         # list every recipe
```

## Making a change

1. Branch off an up-to-date `main`.
2. Make the change, with tests. A bug fix comes with a test that fails
   without it.
3. Run `just check` before every commit, and `just ci` before you open the
   pull request. `just ci` matters most for changes to workflows, scripts or
   `deny.toml`, since it adds shellcheck, PSScriptAnalyzer, cargo-deny,
   cargo-shear, actionlint and zizmor.
4. When a user would notice the change, add a line under `## Unreleased` in
   `CHANGELOG.md`; it becomes the next release's notes.
5. Update the documentation the change touches: `README.md`, `docs/`, and,
   when a convention changes, `CLAUDE.md` or `.claude/rules/`.
6. Open a pull request and fill in the template.

## Pull requests and commits

- **Conventional Commits** (`feat:`, `fix:`, `docs:`, `chore:`, ...), which
  is also what Renovate writes. The pull request title becomes the commit
  message, so it follows the same form.
- **Signed commits.** The `main` ruleset accepts only signed commits, and
  the project signs every commit and tag. Set up
  [commit signing](https://docs.github.com/en/authentication/managing-commit-signature-verification)
  with an SSH or GPG key before your first push.
- **Squash merge only.** Each pull request lands on `main` as one commit,
  and `main`'s history stays linear.
- **CI must be green.** The required checks are `linux (nightly)`,
  `macos (nightly)`, `windows (nightly)` and `stable`, and CodeQL must report
  no new error alert or high-or-higher security alert. Review threads must be
  resolved before merging.

## Dependencies

Ask in an issue before adding a crate, dev- and build-dependencies
included. Every dependency costs compile time, binary size and supply-chain
surface, and it must pass `deny.toml`'s licence, advisory and source
policy. [.claude/skills/add-dependency/SKILL.md](.claude/skills/add-dependency/SKILL.md)
is the checklist (it is written for Claude Code, and it works the same by
hand): check the chosen crate for the job, its licence, maintenance and
features, add it with `cargo add`, run `just deny` and `just shear`, and say
why in the commit message.

## Style

The lint set is strict: clippy `pedantic` and `nursery`, `unsafe`
forbidden, and no panics outside tests (`unwrap`, `expect`, indexing,
unchecked arithmetic, `as`). [.claude/rules/rust.md](.claude/rules/rust.md)
has the full rules, and [docs/rust-practices.md](docs/rust-practices.md)
the reasons and sources, including what to write instead of each denied
form. Shell and PowerShell conventions are in
[.claude/rules/scripts.md](.claude/rules/scripts.md), and workflow
conventions in [.claude/rules/github-workflows.md](.claude/rules/github-workflows.md).

## Where things are documented

| file | covers |
| --- | --- |
| [README.md](README.md) | install, usage, the short version of everything else |
| [CLAUDE.md](CLAUDE.md) | the working rules for this codebase |
| [docs/dev-station.md](docs/dev-station.md) | setting up and troubleshooting a machine |
| [docs/releasing.md](docs/releasing.md) | the release runbook and verifying a download |
| [docs/claude-code.md](docs/claude-code.md) | the checked-in Claude Code setup |
| [docs/rust-practices.md](docs/rust-practices.md) | why each lint, tool and crate is here |
| [SECURITY.md](SECURITY.md) | reporting a vulnerability, and the hardening in place |
| [docs/security.md](docs/security.md) | the threat model: each control, the file that implements it, and what was not done |
| [SUPPORT.md](SUPPORT.md) | where to ask questions |

## Working with Claude Code

The repository carries its Claude Code configuration: `CLAUDE.md`,
`.claude/settings.json` (permission rules and a sandbox), path-scoped rules,
skills and a read-only security-reviewer agent.
[docs/claude-code.md](docs/claude-code.md) explains each part and how to
turn parts off for yourself in `.claude/settings.local.json`. Using it is
optional; a change made with or without it goes through the same checks
and review.

## Reporting bugs and asking questions

Open an issue from one of the [issue forms][issues];
[SUPPORT.md](SUPPORT.md) says what to include. Security issues go through
the [security policy](SECURITY.md) instead, never a public issue.

[issues]: https://github.com/justanotherspy/rust-template/issues/new/choose
