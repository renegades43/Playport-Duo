#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
repo=renegades43/Playport-Duo
upstream=playportdev/playport
[[ $GITHUB_REPOSITORY == "$repo" && $GITHUB_REF == refs/heads/main ]]
release=$(gh api "repos/$upstream/releases/latest" --jq 'select(.draft == false and .prerelease == false) | .tag_name')
[[ $release =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::Unrecognized release tag"; exit 1; }
version=${release#v}
tag=duo-$version
echo "Checking $release against $GITHUB_SHA"
# Only public, complete releases count. A draft can be resumed after an upload failure.
gh api --paginate "repos/$repo/releases?per_page=100" --jq '.[] | select(.draft==false and .prerelease==false) | .tag_name' > "$RUNNER_TEMP/versions"
last=$(grep -E '^duo-[0-9]+\.[0-9]+\.[0-9]+$' "$RUNNER_TEMP/versions" | sort -V | tail -1 || true)
if [[ -n $last && $(printf '%s\n' "$last" "$tag" | sort -V | tail -1) == "$last" ]]; then
  echo "Already published $last. No update needed." | tee -a "$GITHUB_STEP_SUMMARY"
  exit 0
fi
git fetch --no-tags "https://github.com/$upstream.git" "refs/tags/$release"
official=$(git rev-parse 'FETCH_HEAD^{commit}')
bootstrap=false
if [[ $release == v0.5.0 ]]; then
  # This build already passed CI. Only its exact downloaded bytes may seed the feed.
  [[ $official == 66458c8a7a5a95aed9b988155c7771a502777371 ]]
  revision=a5103cf1347c9959699b2f3137eceb86bacca219
  git merge-base --is-ancestor "$official" "$revision"
  git merge-base --is-ancestor "$revision" HEAD
  bootstrap=true
else
  # Keep the build and publishing controls on this fork. Stop for manual review
  # if the upstream tag changes them, conflicts, or comes from unrelated history.
  base=$(git merge-base HEAD "$official")
  git merge-base --is-ancestor 66458c8a7a5a95aed9b988155c7771a502777371 "$official"
  if ! git diff --quiet "$base" "$official" -- .github/workflows .github/actions .github/duo build/duo tools/tests/test_release_ci.py; then
    echo "::error::Review changes to build controls before merging $release"; exit 1
  fi
  git config user.name 'github-actions[bot]'
  git config user.email '41898282+github-actions[bot]@users.noreply.github.com'
  git merge --no-ff -m "Merge Playport $release into Playport Duo" "$official"
  revision=$(git rev-parse HEAD)
  if [[ $revision != "$GITHUB_SHA" ]]; then
    git push origin "HEAD:refs/heads/duo-candidate/$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
  fi
fi
{
  echo "revision=$revision"
  echo "official=$official"
  echo "version=$version"
  echo "bootstrap=$bootstrap"
} >> "$GITHUB_OUTPUT"
