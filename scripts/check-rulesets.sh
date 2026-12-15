#!/usr/bin/env bash
# Fail when a status check the main ruleset requires is not the name of a
# job in the CI workflow. GitHub matches a required check by the job's
# `name:` (its id when it has none), so renaming a job without the ruleset
# leaves every pull request waiting for a check that never reports.
#
#   scripts/check-rulesets.sh [RULESET [WORKFLOW...]]
#
# Defaults: .github/rulesets/main.json and .github/workflows/ci.yml. Only
# checks reported by GitHub Actions (integration_id 15368, or none given)
# are compared; a check another app reports is listed and passed over.
# Needs jq and awk, no YAML parser: it reads the block-style YAML these
# workflows are written in. Some jobs cannot be required by their written
# name, so they are left out and a check that names one is reported
# missing: a name that is an expression (`${{ }}`), a job with a `strategy`
# (each matrix leg reports as "name (values)"), and a job that calls a
# reusable workflow with `uses` (its jobs report as "name / job").
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ruleset=${1:-$ROOT/.github/rulesets/main.json}
if [ $# -gt 1 ]; then
  shift
  workflows=("$@")
else
  workflows=("$ROOT/.github/workflows/ci.yml")
fi

command -v jq >/dev/null 2>&1 || {
  echo "check-rulesets: jq is not installed" >&2
  exit 2
}
for f in "$ruleset" "${workflows[@]}"; do
  [ -f "$f" ] || {
    echo "check-rulesets: no such file: $f" >&2
    exit 2
  }
done

# job_names WORKFLOW: the check name of every job, one per line, leaving out
# the jobs above that never report under it. A job is a key one level under
# the top-level `jobs:`; its own `name:`, `strategy:` and `uses:` sit one
# level deeper still, and anything nested further (a step's name or `uses`)
# is ignored.
job_names() {
  awk '
    function unquote(v,   q) {
      sub(/^[ \t]+/, "", v)
      q = substr(v, 1, 1)
      if (q == "\"" || q == "\047") {
        v = substr(v, 2)
        v = substr(v, 1, index(v, q) - 1)
        return v
      }
      sub(/[ \t]+#.*$/, "", v)
      sub(/[ \t]+$/, "", v)
      return v
    }
    function flush(   n) {
      n = (name != "" ? name : id)
      if (id != "" && !renamed && index(n, "${{") == 0) print n
      id = ""; name = ""; keyind = 0; renamed = 0
    }
    /^jobs:[ \t]*(#.*)?$/ { injobs = 1; next }
    !injobs { next }
    /^[^ \t#]/ { flush(); injobs = 0; next }
    /^[ \t]*(#.*)?$/ { next }
    {
      match($0, /^ */)
      ind = RLENGTH
      if (jobind == 0) jobind = ind
      if (ind == jobind) {
        flush()
        id = $0
        sub(/^ */, "", id)
        sub(/:.*$/, "", id)
        id = unquote(id)
        next
      }
      if (keyind == 0) keyind = ind
      if (ind != keyind) next
      if ($0 ~ /^ *name:/) {
        v = $0
        sub(/^ *name:/, "", v)
        name = unquote(v)
      } else if ($0 ~ /^ *(strategy|uses):/) {
        renamed = 1
      }
    }
    END { flush() }
  ' "$1"
}

names="$(for wf in "${workflows[@]}"; do job_names "$wf"; done)"
contexts="$(jq -r '
  [.rules[]? | select(.type == "required_status_checks")
    | .parameters.required_status_checks[]?]
  | .[] | [.context, (.integration_id // "" | tostring)] | @tsv
' "$ruleset")"

if [ -z "$contexts" ]; then
  echo "check-rulesets: $ruleset requires no status checks; nothing to compare"
  exit 0
fi

wf_list="$(printf '%s ' "${workflows[@]}")"
bad=0
while IFS="$(printf '\t')" read -r context integration; do
  if [ -n "$integration" ] && [ "$integration" != 15368 ]; then
    echo "  skip     $context (reported by app $integration, not GitHub Actions)"
    continue
  fi
  if grep -Fxq -- "$context" <<<"$names"; then
    echo "  ok       $context"
  else
    echo "  missing  $context"
    echo "::error file=${ruleset#"$ROOT"/}::required status check '$context' is not the name of a job in ${wf_list% } (a matrix job or a reusable-workflow call reports under another name); rename the job or the check so they match"
    bad=1
  fi
done <<EOF
$contexts
EOF

if [ "$bad" -ne 0 ]; then
  echo "check-rulesets: the job names in ${wf_list% } are:" >&2
  printf '%s\n' "$names" | sed 's/^/  /' >&2
  exit 1
fi
echo "check-rulesets: every required check names a job"
