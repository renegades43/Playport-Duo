#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
[[ $GITHUB_REPOSITORY == renegades43/Playport-Duo && $GITHUB_REF == refs/heads/main ]]
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $REVISION =~ ^[a-f0-9]{40}$ ]]
tag=duo-$VERSION
target=$REVISION
gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha | grep -Fx "$GITHUB_SHA"
cd dist
sha256sum --check SHA256SUMS
# Keep the previous release live until every asset is present.
# A new workflow commit changes the target SHA. Never use that SHA to find a draft.
api="repos/$GITHUB_REPOSITORY/releases"
title="Playport Duo $VERSION"
gh api --paginate --slurp "$api?per_page=100" > ../releases.json
id=$(jq -r --arg tag "$tag" '.[][] | select(.tag_name==$tag) | .id' ../releases.json)
if [[ -z $id ]]; then
  id=$(gh api -X POST "$api" -f tag_name="$tag" -f target_commitish="$target" -F draft=true \
    -f name="$title" -f body="$(cat ../.github/duo/RELEASE.md)" --jq .id)
fi
[[ $id =~ ^[0-9]+$ ]]
echo "Verifying draft $id for $tag"
gh api "$api/$id" > ../draft.json
jq -e --arg tag "$tag" --arg title "$title" \
  '.draft and .tag_name==$tag and .name==$title and .author.login=="github-actions[bot]"' ../draft.json
# Resume only this bot's draft. Keep every already verified asset intact.
python3 - "$api/$id" <<'PY'
import hashlib, http.client, json, os, pathlib, re, subprocess, sys

path = sys.argv[1]
prior = {a["name"]: a for a in json.load(open("../draft.json"))["assets"]}
files = sorted(pathlib.Path(".").iterdir())
if prior.keys() - {f.name for f in files}:
    sys.exit("Unexpected assets in draft. Review before publishing.")
for f in files:
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]*", f.name) or not f.is_file() or f.is_symlink():
        sys.exit("Unexpected distribution file")
    with f.open("rb") as stream:
        digest = "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest()
    existing = prior.get(f.name)
    if existing:
        if existing["state"] == "uploaded" and existing.get("digest") == digest:
            print("Already verified", f.name, flush=True)
            continue
        # Only incomplete or stale assets in the verified, unpublished draft.
        subprocess.run(["gh", "api", "-X", "DELETE", path.rsplit("/", 1)[0] +
                        "/assets/" + str(existing["id"]), "--silent"], check=True)
    headers = {"Authorization": "Bearer " + os.environ["GH_TOKEN"], "User-Agent": "Playport-Duo",
               "Content-Type": "application/json" if f.name == "source.json" else "application/octet-stream",
               "Content-Length": str(f.stat().st_size)}
    conn = http.client.HTTPSConnection("uploads.github.com", timeout=600)
    with f.open("rb") as stream:
        conn.request("POST", f"/{path}/assets?name={f.name}", body=stream, headers=headers)
    response = conn.getresponse()
    asset = json.load(response)
    conn.close()
    if response.status != 201 or asset.get("state") != "uploaded" or asset.get("digest") != digest:
        sys.exit(f"Upload failed for {f.name}: HTTP {response.status}, {asset.get('message', 'check digest')}")
    print("Uploaded and verified", f.name, flush=True)
PY
gh api "repos/$GITHUB_REPOSITORY/releases/$id" > ../assets.json
python3 - <<'PY'
import hashlib, json, pathlib
release=json.load(open('../assets.json'))
assert release['draft']
remote={a['name']: a['digest'] for a in release['assets'] if a['state']=='uploaded'}
local={p.name:'sha256:'+hashlib.file_digest(p.open('rb'),'sha256').hexdigest() for p in pathlib.Path('.').iterdir()}
assert remote == local, (remote,local)
PY
if [[ $GITHUB_SHA != "$REVISION" ]]; then
  # Fast forward only a tested merge, never overwrite newer work.
  gh api "repos/$GITHUB_REPOSITORY/git/ref/heads/main" --jq .object.sha | grep -Fx "$GITHUB_SHA"
  gh api -X PATCH "repos/$GITHUB_REPOSITORY/git/refs/heads/main" -f sha="$REVISION" -F force=false --silent
fi
gh api -X PATCH "$api/$id" -f target_commitish="$target" -F draft=false -f make_latest=true --jq .html_url
url="https://github.com/$GITHUB_REPOSITORY/releases/latest/download"
curl -fsSL --retry 6 --retry-all-errors "$url/source.json" -o ../public.json
cmp source.json ../public.json
ipa=$(jq -er '.apps[0].versions[0].downloadURL' ../public.json)
[[ $ipa == "https://github.com/$GITHUB_REPOSITORY/releases/download/$tag/Playport-Duo.ipa" ]]
jq -e --arg url "$ipa" --arg version "$VERSION" --argjson size "$(stat -c %s Playport-Duo.ipa)" \
  '.apps[0] | .downloadURL==$url and .version==$version and .versions[0].size==$size and
   .versions[0].version==$version and .bundleIdentifier=="io.github.renegades43.playportduo"' ../public.json
curl -fsSL --retry 5 --retry-all-errors "$ipa" -o ../public.ipa
cmp Playport-Duo.ipa ../public.ipa
sha256sum ../public.ipa
echo "Verified public download $ipa ($(stat -c %s ../public.ipa) bytes)"
vpn=$(jq -er '.apps[1].versions[0].downloadURL' ../public.json)
[[ $vpn == "https://github.com/$GITHUB_REPOSITORY/releases/download/$tag/DuoLoop.ipa" ]]
jq -e --arg url "$vpn" --argjson size "$(stat -c %s DuoLoop.ipa)" \
  '.apps[1] | .bundleIdentifier=="io.github.renegades43.duoloop" and .downloadURL==$url and
   .versions[0].version==.version and .versions[0].size==$size and .size==$size' ../public.json
curl -fsSL --retry 5 --retry-all-errors "$vpn" -o ../public-loop.ipa
cmp DuoLoop.ipa ../public-loop.ipa
sha256sum ../public-loop.ipa ../public.json
echo "Verified public download $vpn ($(stat -c %s ../public-loop.ipa) bytes)"
echo "Feather source verified: $url/source.json" | tee -a "$GITHUB_STEP_SUMMARY"
if [[ $GITHUB_SHA != "$REVISION" ]]; then
  # Remove only the temporary branch whose exact commit is now on main.
  branch="heads/duo-candidate/$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
  if [[ $(gh api "repos/$GITHUB_REPOSITORY/git/ref/$branch" --jq .object.sha) == "$REVISION" ]]; then
    gh api -X DELETE "repos/$GITHUB_REPOSITORY/git/refs/$branch" --silent
  fi
fi
