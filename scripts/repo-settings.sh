#!/usr/bin/env bash
# Apply the GitHub settings a template cannot carry in files. Run it once,
# as a repository admin, on each repository generated from this one (after
# the template cleanup pull request has merged), and again after changing
# this file or .github/rulesets/*.json. Every write is idempotent.
#
#   scripts/repo-settings.sh [--dry-run] [--repo OWNER/NAME] [--reviewer LOGIN]
#
#   --dry-run          print every write it would make and make none (the
#                      reads still run, to show what would change)
#   --repo OWNER/NAME  the repository (default: this checkout's `origin`)
#   --reviewer LOGIN   the release environment's required reviewer
#                      (default: the account gh is signed in as)
#
# What it changes, and why:
#   merge settings       squash only, the commit titled and described by the
#                        pull request (one commit per pull request on a
#                        linear main), head branches deleted on merge, the
#                        "update branch" button on, and auto-merge allowed:
#                        the shared Renovate preset automerges non-major,
#                        digest and lock file updates once CI is green
#                        (renovate.json keeps a moved action tag and
#                        TruffleHog for a human), and Renovate merges
#                        through GitHub's auto-merge
#   secret scanning      secret scanning, push protection and generic
#                        (non-provider) patterns, where the plan offers them
#   dependency graph     with Dependabot alerts: the dependency review
#                        workflow needs the graph and Renovate reads the
#                        alerts. Dependabot security updates are left as they
#                        are, since Renovate is the updater
#   private vulnerability reporting
#                        SECURITY.md sends reports there
#   CodeQL default setup off: codeql.yml is the advanced setup, and GitHub
#                        rejects its results while the default setup is on
#   Actions              enabled, every action pinned to a full commit SHA,
#                        and the workflow token read-only by default and
#                        unable to approve pull requests
#   rulesets             every .github/rulesets/*.json, created or updated by
#                        its name (main: pull requests, signed commits,
#                        linear history, the CI checks and CodeQL; release
#                        tags: only admins create v* tags; release tags
#                        locked: no bypass, signed, never moved or deleted)
#   release environment  the reviewer, self-review allowed (a sole maintainer
#                        approves their own releases), no admin bypass, and
#                        deployments from v* tags only (release.yml checks
#                        all of this before it publishes anything)
#   immutable releases   a published release's assets and tag are frozen
#
# A feature the repository's plan or visibility does not offer (HTTP 403,
# 404 or 422, or 409 where the owning organization decides the setting) is a
# warning and the script carries on: rulesets, environment reviewers and
# secret scanning on a private repository on GitHub Free, for example. Every
# plan offers rulesets, the release environment and immutable releases on a
# public repository, so there a refusal of any of them stops the script, as
# any other failure does. Needs gh, signed in as an admin of the repository,
# and jq; gh holds the token, and nothing here prints it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DRY_RUN=0
REPO=
REVIEWER=
WARNINGS=0

usage() {
  awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

die() {
  echo "repo-settings: $*" >&2
  exit 1
}

warn() {
  echo "  warning: $*" >&2
  WARNINGS=$((WARNINGS + 1))
}

step() {
  printf '\n== %s\n' "$*"
}

while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) DRY_RUN=1 ;;
    --repo)
      [ $# -ge 2 ] || die "--repo needs OWNER/NAME"
      REPO=$2
      shift
      ;;
    --repo=*) REPO=${1#*=} ;;
    --reviewer)
      [ $# -ge 2 ] || die "--reviewer needs a GitHub login"
      REVIEWER=$2
      shift
      ;;
    --reviewer=*) REVIEWER=${1#*=} ;;
    -h | --help)
      usage
      exit 0
      ;;
    *) die "unknown argument: $1 (see --help)" ;;
  esac
  shift
done

command -v gh >/dev/null 2>&1 || die "gh is not installed (https://cli.github.com)"
command -v jq >/dev/null 2>&1 || die "jq is not installed"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/repo-settings.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

# origin_repo: OWNER/NAME from this checkout's `origin` remote. Only the
# parsed name is ever printed: a remote URL can carry a token.
origin_repo() {
  local url
  url="$(git -C "$ROOT" remote get-url origin 2>/dev/null)" || return 1
  url=${url%/}
  url=${url%.git}
  case $url in
    *://*)
      url=${url#*://}
      url=${url#*@}
      ;;
    *@*:*)
      url=${url#*@}
      url=${url/://}
      ;;
  esac
  case $url in
    github.com/*/*) url=${url#github.com/} ;;
    *) return 1 ;;
  esac
  case $url in
    */*/*) return 1 ;;
  esac
  printf '%s\n' "$url"
}

# api METHOD PATH [JSON]: one REST call through gh. Sets STATUS (the HTTP
# status, empty when no response came back) and BODY (the response body).
api() {
  local method=$1 path=$2 data=${3-} out
  local args=(api --method "$method" --include
    -H "Accept: application/vnd.github+json"
    -H "X-GitHub-Api-Version: 2022-11-28"
    "$path")
  if [ -n "$data" ]; then
    out="$(printf '%s' "$data" | gh "${args[@]}" --input - 2>"$TMP/err")" || true
  else
    out="$(gh "${args[@]}" </dev/null 2>"$TMP/err")" || true
  fi
  # --include prints the status line, the headers, a blank line, the body.
  STATUS="$(printf '%s\n' "$out" | awk 'NR == 1 && /^HTTP\// { print $2 }')"
  BODY="$(printf '%s\n' "$out" | awk 'body { print; next } /^\r?$/ { body = 1 }')"
}

# judge LEVEL WHAT: decide on the last call. 2xx returns 0. For a `feature`
# call, a plan-gated status warns and returns 1; anything else dies.
judge() {
  local level=$1 what=$2 msg
  case $STATUS in
    2??) return 0 ;;
    "") die "$what: no response from GitHub: $(head -n 1 "$TMP/err")" ;;
  esac
  # The message, then each validation error GitHub lists with it.
  msg="$(printf '%s' "$BODY" | jq -r '[.message // empty] + [.errors[]? |
    if type == "string" then . else (.message // tostring) end] | join("; ")' 2>/dev/null || true)"
  if [ "$level" = feature ]; then
    case $STATUS in
      403 | 404 | 409 | 422)
        warn "$what: HTTP $STATUS${msg:+ ($msg)}; skipped (the plan, the visibility or the owning organization decides this one)"
        return 1
        ;;
    esac
  fi
  die "$what: HTTP $STATUS${msg:+ ($msg)}"
}

# get LEVEL PATH: a read. Under --dry-run every failure is a warning, so a
# dry run degrades instead of stopping; otherwise LEVEL decides, as in judge.
get() {
  local level=$1 path=$2
  api GET "$path"
  case $STATUS in
    2??) return 0 ;;
  esac
  if [ "$DRY_RUN" = 1 ]; then
    warn "GET $path: ${STATUS:-no response}; the dry run carries on without it"
    return 1
  fi
  judge "$level" "GET $path"
}

# write LEVEL METHOD PATH [JSON]: one change, or under --dry-run the change
# it would make. Returns 1 when a plan-gated feature was skipped.
write() {
  local level=$1 method=$2 path=$3 data=${4-}
  if [ "$DRY_RUN" = 1 ]; then
    printf '  would %s %s\n' "$method" "$path"
    if [ -n "$data" ]; then
      printf '%s\n' "$data" | jq . | sed 's/^/      /'
    fi
    BODY=
    return 0
  fi
  printf '  %s %s\n' "$method" "$path"
  api "$method" "$path" "$data"
  judge "$level" "$method $path"
}

if [ -z "$REPO" ]; then
  REPO="$(origin_repo)" || die "cannot tell the GitHub repository from 'origin'; pass --repo OWNER/NAME"
fi
[[ $REPO =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]] || die "--repo must be OWNER/NAME, not '$REPO'"
if [ -n "$REVIEWER" ] && [[ ! $REVIEWER =~ ^[A-Za-z0-9-]+$ ]]; then
  die "--reviewer must be a GitHub login, not '$REVIEWER'"
fi

if [ "$DRY_RUN" = 1 ]; then
  echo "Dry run on $REPO: nothing is written."
else
  echo "Applying settings to $REPO."
fi

# --- the repository ------------------------------------------------------------

step "repository"
PRIVATE=unknown
if get core "repos/$REPO"; then
  PRIVATE="$(printf '%s' "$BODY" | jq -r '.private')"
  if [ "$(printf '%s' "$BODY" | jq -r '.permissions.admin // false')" != true ]; then
    if [ "$DRY_RUN" = 1 ]; then
      warn "you are not an admin of $REPO; the writes below would fail"
    else
      die "you must be an admin of $REPO to change its settings"
    fi
  fi
  echo "  $(printf '%s' "$BODY" | jq -r '"\(.full_name): \(.visibility), default branch \(.default_branch)"')"
fi
if [ "$PRIVATE" = true ]; then
  echo "  Private: rulesets, environment reviewers, secret scanning and CodeQL"
  echo "  depend on the plan; whatever it does not offer is skipped with a warning."
fi
# The level for what only a private repository's plan can withhold: the
# rulesets, the release environment and immutable releases. On a public
# repository a refusal there is a real failure, not a plan's limit.
GATED=feature
if [ "$PRIVATE" = false ]; then
  GATED=core
fi

if [ -z "$REVIEWER" ] && get core user; then
  REVIEWER="$(printf '%s' "$BODY" | jq -r '.login')"
fi
# The reviewer's id as a JSON value: the number, or in a dry run that could
# not read it a placeholder string, so the plan still prints.
REVIEWER_ID="$(jq -n --arg login "${REVIEWER:-you}" '"<id of \($login)>"')"
if [ -n "$REVIEWER" ] && get core "users/$REVIEWER"; then
  REVIEWER_ID="$(printf '%s' "$BODY" | jq '.id')"
  REVIEWER="$(printf '%s' "$BODY" | jq -r '.login')"
fi
REVIEWER=${REVIEWER:-you}

# --- merging -------------------------------------------------------------------

step "merge settings: squash only, auto-merge, delete merged branches"
write core PATCH "repos/$REPO" "$(jq -n '{
  allow_squash_merge: true,
  allow_merge_commit: false,
  allow_rebase_merge: false,
  squash_merge_commit_title: "PR_TITLE",
  squash_merge_commit_message: "PR_BODY",
  delete_branch_on_merge: true,
  allow_update_branch: true,
  allow_auto_merge: true
}')"

# --- security features ---------------------------------------------------------

# secret_enabled FIELD: whether the last response shows FIELD enabled. A
# repository PATCH that GitHub accepts can still leave a feature off.
secret_enabled() {
  [ "$(printf '%s' "$BODY" | jq -r --arg f "$1" '.security_and_analysis[$f].status // "absent"' 2>/dev/null)" = enabled ]
}

step "secret scanning and push protection"
if write feature PATCH "repos/$REPO" "$(jq -n '{security_and_analysis: {
  secret_scanning: {status: "enabled"},
  secret_scanning_push_protection: {status: "enabled"}
}}')" && [ "$DRY_RUN" = 0 ]; then
  for f in secret_scanning secret_scanning_push_protection; do
    secret_enabled "$f" || warn "$f is still not enabled; the plan may not offer it here"
  done
fi

# Asked for on its own, so a plan without it cannot fail the request above.
step "secret scanning for generic (non-provider) patterns"
if write feature PATCH "repos/$REPO" "$(jq -n '{security_and_analysis: {
  secret_scanning_non_provider_patterns: {status: "enabled"}
}}')" && [ "$DRY_RUN" = 0 ]; then
  secret_enabled secret_scanning_non_provider_patterns ||
    warn "secret_scanning_non_provider_patterns is still not enabled; the plan may not offer it here"
fi

step "dependency graph and Dependabot alerts"
write feature PUT "repos/$REPO/vulnerability-alerts" || true

step "private vulnerability reporting"
write feature PUT "repos/$REPO/private-vulnerability-reporting" || true

step "CodeQL default setup off (codeql.yml is the advanced setup)"
write feature PATCH "repos/$REPO/code-scanning/default-setup" \
  "$(jq -n '{state: "not-configured"}')" || true

# --- Actions -------------------------------------------------------------------

step "Actions: enabled, actions pinned to a full commit SHA"
# The allowed-actions policy is kept as it is; only the pinning rule is added.
ALLOWED=all
if get feature "repos/$REPO/actions/permissions"; then
  ALLOWED="$(printf '%s' "$BODY" | jq -r '.allowed_actions // "all"')"
fi
write feature PUT "repos/$REPO/actions/permissions" "$(jq -n --arg allowed "$ALLOWED" '{
  enabled: true,
  allowed_actions: $allowed,
  sha_pinning_required: true
}')" || true

step "Actions: read-only workflow token that cannot approve pull requests"
write feature PUT "repos/$REPO/actions/permissions/workflow" "$(jq -n '{
  default_workflow_permissions: "read",
  can_approve_pull_request_reviews: false
}')" || true

# --- rulesets ------------------------------------------------------------------

step "rulesets: .github/rulesets/*.json, matched by name"

# The code_scanning rule blocks every merge where code scanning has no
# results. A private repository has them only with GitHub Code Security,
# which codeql.yml's CODE_SECURITY variable says it has.
KEEP_CODE_SCANNING=true
if [ "$PRIVATE" = true ]; then
  KEEP_CODE_SCANNING=false
  # A missing variable is a 404 and simply means no.
  api GET "repos/$REPO/actions/variables/CODE_SECURITY"
  if [ "$STATUS" = 200 ] && [ "$(printf '%s' "$BODY" | jq -r '.value')" = true ]; then
    KEEP_CODE_SCANNING=true
  fi
fi

# known: listed; unknown: a dry run that could not list them; unavailable:
# the plan offers no rulesets here (the warning has been printed).
RULESETS=unknown
EXISTING_RULESETS='[]'
if get "$GATED" "repos/$REPO/rulesets?includes_parents=false&per_page=100"; then
  RULESETS=known
  EXISTING_RULESETS="$BODY"
elif [ "$DRY_RUN" = 0 ]; then
  RULESETS=unavailable
fi

for file in "$ROOT"/.github/rulesets/*.json; do
  [ -f "$file" ] || continue
  [ "$RULESETS" != unavailable ] || break
  rel=${file#"$ROOT"/}
  jq -e 'type == "object" and (.name | type == "string")' "$file" >/dev/null ||
    die "$rel is not a ruleset (an object with a name)"
  name="$(jq -r '.name' "$file")"
  echo "  '$name' from $rel"
  body="$(jq -c . "$file")"
  if [ "$KEEP_CODE_SCANNING" = false ] &&
    [ "$(printf '%s' "$body" | jq '[.rules[]? | select(.type == "code_scanning")] | length')" != 0 ]; then
    warn "private repository without CODE_SECURITY=true: leaving out the code_scanning rule, which would block every merge"
    body="$(printf '%s' "$body" | jq -c 'del(.rules[] | select(.type == "code_scanning"))')"
  fi
  id="$(printf '%s' "$EXISTING_RULESETS" | jq -r --arg name "$name" \
    '[.[] | select(.name == $name and .source_type == "Repository")][0].id // empty')"
  if [ -n "$id" ]; then
    write "$GATED" PUT "repos/$REPO/rulesets/$id" "$body" || true
  else
    if [ "$RULESETS" = unknown ]; then
      echo "  (the existing rulesets could not be listed: a real run PUTs to the one named '$name' if it exists)"
    fi
    write "$GATED" POST "repos/$REPO/rulesets" "$body" || true
  fi
done

# --- the release environment ---------------------------------------------------

ENV_PATH="repos/$REPO/environments/release"
step "release environment: $REVIEWER approves, v* tags only"
env_body="$(jq -n --argjson id "$REVIEWER_ID" '{
  wait_timer: 0,
  prevent_self_review: false,
  reviewers: [{type: "User", id: $id}],
  can_admins_bypass: false,
  deployment_branch_policy: {protected_branches: false, custom_branch_policies: true}
}')"
ENV_OK=true
if ! write "$GATED" PUT "$ENV_PATH" "$env_body"; then
  # Only a private repository gets here: on a public one a refusal stops
  # the script. Pro and Team offer environments on private repositories but
  # not their reviewers: keep the tag rule at least. release.yml's approval
  # gate is then missing, and the warning above says so.
  echo "  retrying without the reviewer, for a plan that offers only deployment policies"
  if write feature PUT "$ENV_PATH" "$(jq -n '{
    deployment_branch_policy: {protected_branches: false, custom_branch_policies: true}
  }')"; then
    warn "the release environment has no required reviewer: nothing stops a v* tag from publishing the cask unapproved"
  else
    ENV_OK=false
  fi
fi

if [ "$ENV_OK" = true ]; then
  step "release environment: exactly one deployment policy, the tag v*"
  HAVE_TAG_RULE=false
  if get "$GATED" "$ENV_PATH/deployment-branch-policies?per_page=100"; then
    policies="$(printf '%s' "$BODY" | jq -c '.branch_policies // [] | .[] | {id, name, type}')"
    while IFS= read -r policy; do
      [ -n "$policy" ] || continue
      if [ "$(printf '%s' "$policy" | jq -r '"\(.type) \(.name)"')" = "tag v*" ]; then
        HAVE_TAG_RULE=true
        continue
      fi
      echo "  removing $(printf '%s' "$policy" | jq -r '"the \(.type) rule \(.name)"')"
      write "$GATED" DELETE "$ENV_PATH/deployment-branch-policies/$(printf '%s' "$policy" | jq -r '.id')" || true
    done <<EOF
$policies
EOF
  fi
  if [ "$HAVE_TAG_RULE" = true ]; then
    echo "  the tag rule v* is in place"
  else
    write "$GATED" POST "$ENV_PATH/deployment-branch-policies" \
      "$(jq -n '{name: "v*", type: "tag"}')" || true
  fi
fi

# --- releases ------------------------------------------------------------------

step "immutable releases"
write "$GATED" PUT "repos/$REPO/immutable-releases" || true

echo
if [ "$DRY_RUN" = 1 ]; then
  echo "Dry run finished with $WARNINGS warning(s); nothing was changed."
else
  echo "Done with $WARNINGS warning(s)."
fi
