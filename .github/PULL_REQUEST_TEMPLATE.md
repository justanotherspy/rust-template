## Summary

<!-- What does this change do, and why? Link the issue it closes, if any. -->

## Changes

-

## Checklist

- [ ] `just check` passes (and `just ci` for changes to workflows, scripts, `deny.toml` or the justfile)
- [ ] Tests added or updated where it makes sense
- [ ] `CHANGELOG.md` `## Unreleased` updated for user-visible changes
- [ ] Docs updated where behaviour or conventions changed (`README.md`, `docs/`, `CLAUDE.md` or `.claude/rules/`)

### Security

- [ ] No new dependency without discussion in an issue first, and `just deny` passes
- [ ] No secrets, tokens or credentials in the diff
- [ ] Workflow changes keep actions pinned to full commit SHAs, least-privilege `permissions:`, and `persist-credentials: false` on every checkout that does not push
- [ ] Nothing sets `RUSTFLAGS` (it replaces `.cargo/config.toml`'s flags)
