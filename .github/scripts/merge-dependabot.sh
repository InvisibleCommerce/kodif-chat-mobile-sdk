#!/usr/bin/env bash
set -euo pipefail

# Approval is provided by shipped-admin (routine updates) or the dependency review
# workflow (exceptions). GitHub's merge API still enforces reviews and required checks.
repo="${GITHUB_REPOSITORY:?}"
numbers=$(gh api --paginate --slurp "repos/$repo/pulls?state=open&base=main&per_page=100" |
  jq -r --arg repo "$repo" '.[][] | select(.user.login == "dependabot[bot]" and
    .head.repo.full_name == $repo and .draft == false) | .number')

merge_pull() {
  local number="$1" snapshot head pull commits ref activity
  snapshot=$(gh pr view "$number" --repo "$repo" --json headRefOid,reviewDecision,statusCheckRollup) || return 1
  # This workflow's own pending/previous merge job is not a test gate.
  if ! jq -e '.reviewDecision == "APPROVED" and
    ([.statusCheckRollup[] | select(.name != "Merge Dependabot updates")] | length > 0) and
    all(.statusCheckRollup[] | select(.name != "Merge Dependabot updates");
      (.__typename == "CheckRun" and .status == "COMPLETED" and .conclusion == "SUCCESS") or
      (.__typename == "StatusContext" and .state == "SUCCESS"))' <<<"$snapshot" >/dev/null; then
    echo "PR $number is waiting for approval or successful checks."
    return 0
  fi
  head=$(jq -r .headRefOid <<<"$snapshot") || return 1
  pull=$(gh api "repos/$repo/pulls/$number") || return 1
  if ! jq -e --arg head "$head" --arg repo "$repo" '.state == "open" and .draft == false and
    .base.ref == "main" and .user.login == "dependabot[bot]" and .head.repo.full_name == $repo and
    .head.sha == $head' <<<"$pull" >/dev/null; then
    echo "PR $number changed while checking it."
    return 0
  fi

  # A signed bot commit can be replayed by a person, so check push history as well.
  commits=$(gh api --paginate --slurp "repos/$repo/pulls/$number/commits?per_page=100") || return 1
  ref=$(jq -r '.head.ref | @uri' <<<"$pull") || return 1
  activity=$(gh api --paginate --slurp "repos/$repo/activity?ref=refs%2Fheads%2F$ref&per_page=100") || return 1
  if ! jq -e --arg head "$head" 'flatten | length > 0 and .[-1].sha == $head and
    all(.[]; .author.login == "dependabot[bot]" and .commit.verification.verified == true)' <<<"$commits" >/dev/null ||
    ! jq -e --arg head "$head" 'flatten | length > 0 and .[0].after == $head and
      all(.[]; .actor.login == "dependabot[bot]")' <<<"$activity" >/dev/null; then
    echo "PR $number does not have an untouched, verified Dependabot branch."
    return 0
  fi

  # No --admin, bypass or approval writes. A moving head or unmet protection fails
  # the request. This SDK publishes only on tags; merging does not publish a package.
  gh api --method PUT "repos/$repo/pulls/$number/merge" -f merge_method=merge -f "sha=$head" |
    jq -e '.merged == true' >/dev/null || return 1
  echo "Merged Dependabot PR $number at $head."
}

failed=0
for number in $numbers; do
  if ! merge_pull "$number"; then
    echo "PR $number could not be checked or merged; continuing with the remaining updates." >&2
    failed=1
  fi
done
exit "$failed"
