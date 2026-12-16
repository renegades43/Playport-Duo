#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
[[ $GITHUB_REPOSITORY == renegades43/Playport-Duo && $GITHUB_REF == refs/heads/main ]]
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $REVISION =~ ^[a-f0-9]{40}$ ]]
tag=duo-$VERSION
target=$REVISION
if [[ $BOOTSTRAP == true ]]; then target=$GITHUB_SHA; fi
gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha | grep -Fx "$GITHUB_SHA"
cd dist
sha256sum --check SHA256SUMS
# Keep the previous release live until every asset is present.
id=$(gh api --paginate "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq ".[] | select(.tag_name==\"$tag\" and .draft and .target_commitish==\"$target\") | .id")
if [[ -z $id ]]; then
  gh release create "$tag" -R "$GITHUB_REPOSITORY" --target "$target" --draft \
    --title "Playport Duo $VERSION" --notes-file ../.github/duo/RELEASE.md
  id=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=100" --jq ".[] | select(.tag_name==\"$tag\" and .draft and .target_commitish==\"$target\") | .id")
fi
[[ $id =~ ^[0-9]+$ ]]
gh release upload "$tag" -R "$GITHUB_REPOSITORY" --clobber ./*
gh api "repos/$GITHUB_REPOSITORY/releases/$id" > ../assets.json
python3 - <<'PY'
import hashlib, json, pathlib
release=json.load(open('../assets.json'))
assert release['draft']
remote={a['name']: a['digest'] for a in release['assets'] if a['state']=='uploaded'}
local={p.name:'sha256:'+hashlib.file_digest(p.open('rb'),'sha256').hexdigest() for p in pathlib.Path('.').iterdir()}
assert remote == local, (remote,local)
PY
if [[ $BOOTSTRAP == false && $GITHUB_SHA != "$REVISION" ]]; then
  # Fast forward only a tested merge, never overwrite newer work.
  gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha | grep -Fx "$GITHUB_SHA"
  gh api -X PATCH "repos/$GITHUB_REPOSITORY/git/refs/heads/main" -f sha="$REVISION" -F force=false --silent
fi
gh api -X PATCH "repos/$GITHUB_REPOSITORY/releases/$id" -F draft=false -f make_latest=true --silent
url="https://github.com/$GITHUB_REPOSITORY/releases/latest/download"
curl -fsSL --retry 6 --retry-all-errors "$url/source.json" -o ../public.json
cmp source.json ../public.json
curl -fsSL --retry 4 --retry-all-errors --range 0-3 "$url/Playport-Duo.ipa" -o ../header
head -c 4 ../header | cmp - <(printf 'PK\003\004')
echo "Feather source verified: $url/source.json" | tee -a "$GITHUB_STEP_SUMMARY"
if [[ $BOOTSTRAP == false && $GITHUB_SHA != "$REVISION" ]]; then
  # Remove only the temporary branch whose exact commit is now on main.
  branch="heads/duo-candidate/$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
  if [[ $(gh api "repos/$GITHUB_REPOSITORY/git/ref/$branch" --jq .object.sha) == "$REVISION" ]]; then
    gh api -X DELETE "repos/$GITHUB_REPOSITORY/git/refs/$branch" --silent
  fi
fi
