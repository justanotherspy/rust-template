# Claude Code in this repository

The repository carries its own Claude Code setup, so everyone who opens it
starts with the same permissions, sandbox, rules and skills, and a Claude Code
on the web session sets up its toolchain without help. `CLAUDE.md` holds the
working rules; this page says what `.claude/` configures, why, and where it
does not apply.

## What is checked in

| path | what it does |
|---|---|
| `.claude/settings.json` | permission rules, the sandbox, the SessionStart hook, the `justanotherspy` plugin marketplace and the shuck plugin |
| `.claude/hooks/session-start.sh` | installs the toolchain in Claude Code on the web sessions; does nothing anywhere else |
| `.claude/rules/*.md` | rules that load only while Claude works on matching files |
| `.claude/skills/release/` | `/release X.Y.Z`, the release runbook |
| `.claude/skills/add-dependency/` | the checklist before a new crate goes into `Cargo.toml` |
| `.claude/agents/security-reviewer.md` | a read-only subagent that reviews changes for security problems |
| `.claude/skills/rust-lsp/` | a skills-directory plugin that starts rust-analyzer, with clippy as its check |

Personal settings go in `.claude/settings.local.json` and personal
instructions in `CLAUDE.local.md`. Both are gitignored, and both win over the
checked-in files where the two disagree, except for deny rules (below).

## Permissions

Claude Code checks each tool call against the deny rules, then ask, then
allow; the first match decides, and a call that matches nothing prompts.

**Deny** (never runs, no prompt):

- Reading or editing secrets: `.env` and `.env.*` at any depth
  (`.env.example` stays readable), the `secrets/` directory at the
  repository root, `~/.ssh`, `~/.aws`, `~/.gnupg`, cargo's registry
  credentials, the GitHub CLI's config, which holds its token
  (`~/.config/gh`, and `~/AppData/Roaming/GitHub CLI` on native Windows),
  and git's plain-text credential stores (`~/.git-credentials`,
  `~/.config/git/credentials` and `~/.netrc`). A Read deny also stops Edit
  and Write on the path; the Edit deny rules add the notebook tool.
  `secrets/` is anchored at the root (`/secrets/**`) on purpose: in a deny
  rule an unanchored `secrets/**` matches a directory of that name at any
  depth, so a module such as `src/secrets/` would be unreadable to Claude,
  and no user setting can lift a deny.
- `cargo publish`, `login`, `logout`, `owner` and `yank`: registry accounts
  are the maintainer's. `publish = false` in `Cargo.toml` is the real guard
  against an accidental publish; the rule keeps Claude from trying.
- Force pushes: `git push` with `--force` or `-f` anywhere in the command.
  `--force-with-lease` is not matched.

**Ask** (prompts every time, even where an allow rule matches, and even
for a sandboxed command):

- Any Bash command Claude wants to run outside the sandbox
  (`dangerouslyDisableSandbox`). Without this rule, a retry of an allowed
  command such as `cargo build` would run unsandboxed with no prompt.
- Tags and releases: `git tag`, pushing tags (`--tags` or `--follow-tags`
  anywhere in the command, a `refs/tags/` ref, a `vX.Y.Z` ref),
  `gh release`, `just tag` and `just --yes`. The rules read the command
  line, not git's config: with `push.followTags=true`, a plain `git push`
  sends annotated tags too, and nothing prompts. So while a release tag is
  unpushed, Claude pushes branches with `git push --no-follow-tags`
  (`.claude/rules/release.md`).
- `scripts/repo-settings.sh`, also when started as `bash scripts/...`,
  which changes the GitHub repository's settings.

**Allow** (no prompt): a bare `just` and `just --list`; each `just` recipe
that takes no arguments (`just check`, `just ci`, `just clippy` and the
rest) except `watch`, `install` and `hooks`; the recipes that take arguments (`test`, `coverage`, `bench`, `run`,
`setup`) only when given none; `cargo`, `rustup`, `rustc`,
`scripts/setup.sh`, `shellcheck`, `actionlint`, `zizmor`, `shuck`, and
read-only git (`status`, `diff`, `log`, `show`, listing branches).

Outside the sandbox, anything else prompts: `git commit` and `git push`,
`just test greet`, `just release-check`, `just watch` (it never exits),
`just install` (it writes `~/.cargo/bin`) and `just hooks` (it turns on a
git hook that runs outside the sandbox). Inside the sandbox, auto-allow
runs any command that no deny or ask rule matches, a push included,
without a prompt ([the sandbox](#the-sandbox)).

Worth knowing:

- **Bash rules are patterns on the command line, not a security boundary.**
  `Bash(cargo *)` allows `cargo run`, `cargo test`, and every build script
  and proc macro a dependency ships: arbitrary code. The sandbox contains
  that code while a command Claude runs is executing, and only then
  ([what the sandbox does not cover](#what-the-sandbox-does-not-cover)).
- **The `just` rules are exact on purpose.** `Bash(just *)` would also
  allow `just --command <anything>`, `just --shell`, `just -f <file>` and,
  on Windows, anything pasted into a recipe's PowerShell line through its
  arguments: an allow rule for every command, which the deny and ask rules
  would not see. A recipe added to the justfile gets its own exact rule
  only if it is safe to run without a prompt where there is no sandbox.
- **Deny rules cannot be lifted per user.** A deny in any settings file wins
  over an allow in another, so `.claude/settings.local.json` can add rules
  but not remove these. To read a secret on purpose, open it yourself.
- **Allow rules need workspace trust.** Claude Code applies the
  repository's allow rules only after you accept the trust dialog for the
  folder. `/permissions` shows the rules in effect and where each comes from.

## The sandbox

`sandbox.enabled` runs Claude's shell commands, and every program they start,
inside an OS sandbox: Seatbelt on macOS, bubblewrap on Linux and WSL2.
`autoAllowBashIfSandboxed` lets a sandboxed command run without a prompt
(deny and ask rules still apply); the allow list above is what decides where
the sandbox is not running.

What a sandboxed command may do:

- **Write** the working directory (Claude Code's default), apart from the
  files below, and cargo's caches in `~/.cargo`: `registry` (the index,
  downloaded crates and their unpacked sources), `git` (git dependencies),
  `advisory-dbs` (cargo-deny's advisory databases) and cargo's lock and
  cache files `.package-cache`, `.package-cache-mutate` and
  `.global-cache`. On Linux and WSL2 bubblewrap can only open up paths that
  exist, so `scripts/setup.sh` creates them. cargo cannot create the
  journal file beside `.global-cache`, so a sandboxed build skips recording
  when each crate was last used, which only cargo's cache cleaning reads.
- **Not write the rest of `~/.cargo`.** `bin/` is on PATH, `env` (and
  rustup's `env.fish` and `env.nu`) is sourced by your shell, and
  `config.toml` (or the legacy `config`) is read by every later cargo run,
  all of them outside the sandbox, so a build script that could write
  there could escape it. `registry/src` and `git/checkouts` stay writable
  because cargo unpacks crates there during a build; a sandboxed build
  script could therefore change an unpacked crate that a later build
  outside the sandbox compiles.
- **Not write the files in the tree that run without anyone choosing to
  build**: `.githooks/` (git runs the pre-commit hook on every commit),
  `.claude/hooks/` (Claude Code runs the SessionStart hook),
  `.claude/skills/` (a plugin there, rust-lsp among them, starts
  programs when a session opens) and `.vscode/` (the editor reads its
  tasks and settings when it opens the folder). Claude Code already keeps
  `.git/hooks`, `.git/config`, `.mcp.json` and its own settings files
  read-only. These rules bind commands only: Claude's Edit and Write tools
  work outside the sandbox and follow the permission rules, so Claude
  edits these files as usual.
- **The rest of the tree stays writable on purpose**, `justfile`,
  `scripts/`, `.cargo/`, `rust-toolchain.toml` and `.devcontainer/`
  included. Each of them runs only when someone builds, and a build already
  runs the tree's code (`build.rs`, proc macros) outside the sandbox
  ([what the sandbox does not cover](#what-the-sandbox-does-not-cover)), so
  denying them would add little. It would also break git: a sandboxed
  `git pull`, `switch`, `merge`, `rebase`, `stash` or `reset` cannot
  replace a denied file, stops partway and leaves the other files
  updated, and Renovate changes `scripts/` and `.devcontainer/` often.
  That still applies to the four paths above, which change rarely: when a
  git command that changes one of them fails in the sandbox, check
  `git status` before anything else, then run it again outside the
  sandbox (it prompts). Never discard changes to recover.
- **Not write `~/.rustup`.** The rustup proxies only read it in normal runs.
  Installing or updating a toolchain (`just setup`, `rustup update`), like
  `cargo install`, fails in the sandbox; Claude then asks to run it outside.
- **Read** everything except the secret paths in the deny list and the
  credential locations Claude Code hides by default.
- **Reach** crates.io and its index and download hosts, static.rust-lang.org
  (toolchains), and github.com with its release download hosts. Any other
  host prompts.

Every `denyWrite` entry names a path that exists. On Linux the sandbox puts
a 0-byte, read-only placeholder at a denied path that does not exist while
a command runs, and a killed session can leave it behind. So a generated
repository that deletes one of these paths deletes its entry too, and the
list never names a file that does not exist yet: an empty `build.rs` would
turn on a build script and break every build.

Commands that need your credentials (`gh`, a push, a commit signed with an
SSH or GPG key) usually fail inside the sandbox, because it cannot read
`~/.config/gh`, `~/.ssh`, `~/.gnupg` or git's stored credentials. Claude
retries them outside, and you approve each one. A push that succeeds in the
sandbox (through a credential helper the sandbox can still reach) runs
without a prompt unless an ask rule matches it.

### What the sandbox does not cover

The sandbox contains the commands Claude runs, and the programs they start,
while they run. It does not contain:

- **Claude's file tools.** Read, Edit and Write run outside it; the
  permission rules decide what they may touch.
- **What Claude Code starts itself**: hooks (the SessionStart hook here),
  plugin language servers and monitors (rust-lsp's rust-analyzer, shuck's
  monitor) and the git commands behind worktrees. rust-analyzer builds the
  workspace after each edit, so it runs build scripts and proc macros, and
  `cargo clippy` as its check, with your full access. A dependency whose
  build script the sandbox contained during `cargo build` runs again,
  uncontained, in rust-analyzer.
- **What runs later from the tree.** Anything a sandboxed command leaves in
  the working tree runs unsandboxed at the next commit (with `just hooks`,
  `.githooks/pre-commit` runs `just pre-commit`, which runs clippy and so
  every build script), when rust-analyzer rebuilds, and at your next build
  in a terminal. The `denyWrite` list keeps the files that run on their
  own out of reach, but the code and the build's configuration (`src/`,
  `Cargo.toml`, `Cargo.lock`, the `justfile`) stay writable, and so do the
  parts of `.git` a commit writes. Read what changed before you build it
  yourself.
- **Commands run outside it**: a retry you approve, and every command when
  the sandbox cannot start.

So the sandbox keeps a running command from writing outside the tree and
cargo's caches, from reading the secret paths, and from reaching hosts
that are not allowed; it does not make the tree safe to build afterwards.
rust-lsp stays on because diagnostics after each edit are worth it for most
work; turn it off for yourself ([rust-lsp](#plugins)) when you work with
code you do not trust.

Where it runs:

| where | sandbox |
|---|---|
| macOS | built in; nothing to install |
| Linux, WSL2 | needs bubblewrap and socat, which `scripts/setup.sh` installs. Ubuntu 24.04 and later need an AppArmor profile for bubblewrap: [the sandbox section of dev-station.md](dev-station.md#the-claude-code-sandbox) |
| dev container | bubblewrap usually cannot start inside Docker; see [the dev container](#the-dev-container) |
| native Windows, WSL1 | none |
| Claude Code on the web | not used; the cloud VM and its network policy are the boundary |

When the sandbox cannot start, Claude Code runs commands unsandboxed rather
than refusing to start, and the allow list decides what prompts.
`sandbox.failIfUnavailable` is deliberately unset: it would stop Claude Code
from starting on native Windows and in most containers. `/sandbox` shows
whether the sandbox is active and the paths and hosts it allows.

To turn it off for yourself, in `.claude/settings.local.json`:

```json
{ "sandbox": { "enabled": false } }
```

Every command that is not on the allow list then prompts. To go the other
way and forbid unsandboxed retries entirely, choose strict sandbox mode in
`/sandbox` (or set `"allowUnsandboxedCommands": false` in the same file).

## The SessionStart hook

`.claude/settings.json` runs `bash .claude/hooks/session-start.sh` when a
session starts or resumes.

- On a personal machine, a dev container or native Windows it exits at once:
  setting up a machine is `just setup`'s job, done once.
- In a Claude Code on the web session (`CLAUDE_CODE_REMOTE=true`) it runs
  `scripts/setup.sh`, which installs the nightly from `rust-toolchain.toml`,
  just, cargo-nextest and shellcheck at their pinned versions, and writes the
  cargo bin directory to `CLAUDE_ENV_FILE` so every later command finds them.
  A second run takes seconds.
- The setup log goes to `target/session-setup.log`; Claude sees one line,
  which says whether it worked. The hook exits 0 on every path, so it never
  costs a session.

On Windows, Claude Code runs the command in Git Bash, which
`scripts/setup.ps1` installs with Git for Windows. Without Git Bash it falls
back to PowerShell, where the command fails; a SessionStart hook error is
reported and the session goes on.

Cloud sessions with more than one repository, and cloud threads in a Claude
project, load no hooks from the repository. There, ask Claude to run
`bash scripts/setup.sh`, or give the cloud environment a setup script that
installs the same tools.

## Rules

A file in `.claude/rules/` loads when Claude works with a file that matches
its `paths:` front matter, so the Rust style rules are in context while Claude
edits Rust and out of it while it edits a workflow.

| rule | loads for | carries |
|---|---|---|
| `rust.md` | `src/`, `tests/`, `benches/`, `Cargo.toml`, `clippy.toml`, `rustfmt.toml`, `deny.toml` | strict lints and no panics, comments and docs, the crate table |
| `github-workflows.md` | `.github/` | pinning, token permissions, injection, required checks, repository settings as code |
| `scripts.md` | `scripts/`, `.githooks/`, `.claude/hooks/`, `.devcontainer/`, `justfile` | portable bash, PowerShell 5.1, the setup scripts' pins, justfile and hook conventions |
| `release.md` | `CHANGELOG.md`, `release.yml`, `.github/homebrew/`, the release scripts | the changelog format, the release workflow's contract, the declarative cask |

A rule belongs in `CLAUDE.md` when it applies to every change, and in a rule
file when it applies to one kind of file.

## Skills

- **`/release X.Y.Z`** walks a release from the release pull request to
  checking the published release. `disable-model-invocation` means Claude
  never starts it on its own: you type it. It stops where a person has to
  act: the maintainer pushes the signed tag (Claude Code on the web refuses
  tag pushes) and approves the `release` environment.
- **`add-dependency`** is what Claude follows before adding a crate: ask
  first, check the crate table, the licence against `deny.toml`, maintenance
  and features, then `just deny` and `just shear`, and record why in the
  commit.

## The security-reviewer agent

A subagent with Read, Grep and Glob and nothing else, so it can neither run a
command nor change a file. Ask for it by name ("have the security-reviewer
look at this diff"), or let Claude hand it changes to workflows, scripts,
`.claude/settings.json`, `deny.toml`, dependencies or `unsafe` code. Since it
cannot run git, give it the change: paste the diff, or write it to a file
under `target/` (`git diff main... > target/review.diff`) and name the file.
It checks for workflow injection, token permissions, unpinned actions and
downloads, secrets, `unsafe`, panic paths and supply-chain changes, and
reports each finding with its severity, file and line. `/agents` lists it.

## Plugins

**shuck.** `settings.json` registers the `justanotherspy/claude-plugins`
marketplace and enables `shuck@justanotherspy`: a background monitor that
follows the current branch's pull request and tells the session when CI
fails (with the failing step's log), when a review comment arrives and when
a workflow action pin goes stale. So Claude never polls CI in a shell. It
needs the `shuck` binary on PATH (`brew install --cask
justanotherspy/tap/shuck`, or the other ways in the shuck README) and a
GitHub token. Claude Code registers the marketplace once you trust the
folder; if the plugin is not installed by then, run
`/plugin install shuck@justanotherspy`. To turn it off for yourself, in
`.claude/settings.local.json`:

```json
{ "enabledPlugins": { "shuck@justanotherspy": false } }
```

**rust-lsp.** `.claude/skills/rust-lsp/` is a skills-directory plugin that
starts rust-analyzer (a component of the toolchain in `rust-toolchain.toml`)
with clippy as its check command, so Claude gets diagnostics after each edit,
go to definition and find references. A project's language servers start only
after the folder is trusted. rust-analyzer runs outside the sandbox, with
your full access ([what the sandbox does not cover](#what-the-sandbox-does-not-cover));
it loads as `rust-lsp@skills-dir`, which `/plugin` or
`claude plugin disable rust-lsp@skills-dir` turns off for you. After
editing `.lsp.json`, run `/reload-plugins`; when diagnostics do not
appear, the Errors tab of `/plugin` says why.
`claude plugin validate .claude/skills/rust-lsp` checks the manifest.

## Local and Claude Code on the web

| | local | Claude Code on the web |
|---|---|---|
| deny and ask rules, the hook | apply | apply in a session with one repository; not in a session with several, nor in a Claude project's cloud thread |
| allow rules | apply once the folder is trusted | not applied: the session starts without workspace trust |
| sandbox | on where the OS supports it | not used |
| rules, skills, the agent | load | load (a project's cloud thread may skip skills and agents) |
| shuck | runs once the folder is trusted | not available: the session does not add the repository's marketplace |
| rust-lsp | starts once the folder is trusted | plugin language servers do not start |
| toolchain | `just setup`, once | the SessionStart hook, every session |
| pushing a release tag | the maintainer pushes it | refused; the maintainer pushes it from their machine |

The environment's default network level (Limited, with package managers
allowed) covers every host `scripts/setup.sh` downloads from. A custom
allowlist needs the hosts [dev-station.md](dev-station.md#claude-code-on-the-web)
lists.

## Native Windows

- Claude Code runs its Bash tool and this repository's hook in Git Bash, and
  Git for Windows runs `.githooks/pre-commit` with the same bash.
  `scripts/setup.ps1` installs Git for Windows when git is missing; if
  Claude Code cannot find Git Bash, set
  `CLAUDE_CODE_GIT_BASH_PATH` to `C:\Program Files\Git\bin\bash.exe`.
- There is no sandbox. Commands on the allow list, `just check` and `cargo`
  among them, run with your full access and no prompt; everything else
  prompts.
  Use WSL2 for work that wants the sandbox.
- `just` recipes run in Windows PowerShell whichever shell calls them, so
  Claude runs `just check` from Git Bash as it would anywhere else.

## The dev container

`.devcontainer/devcontainer.json` installs Claude Code through its dev
container feature. A named volume at `/home/vscode/.claude`, with
`CLAUDE_CONFIG_DIR` pointing at it, keeps the login across rebuilds.

bubblewrap usually cannot create its namespaces inside Docker, so the sandbox
does not start there and Claude Code runs commands unsandboxed. Setting
`"enableWeakerNestedSandbox": true` under `sandbox` in your
`.claude/settings.local.json` lets it run with weaker isolation; the container
is the stronger boundary either way.

The container has no egress firewall
([dev-station.md](dev-station.md#devcontainer-and-codespaces) says why). For
unattended runs with `--dangerously-skip-permissions`, use Anthropic's
reference container or Claude Code on the web.

## Checking the setup

```sh
jq empty .claude/settings.json                     # strict JSON
claude plugin validate .claude/skills/rust-lsp     # the LSP plugin's manifest
```

In a session: `/permissions` (rules and their sources), `/sandbox` (whether
it is active, and what it allows), `/hooks`, `/memory` (which instruction
files loaded), `/agents`, `/plugin` and `/status`.
