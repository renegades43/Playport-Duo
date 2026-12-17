#!/usr/bin/env bash
set -euo pipefail
source build/duo/xcode.sh
root=$PWD
revision=888923552b94d112f2779cce50f45a94c6ebdcc2
work=$(mktemp -d "$RUNNER_TEMP/duoloop.XXXXXX")
cd "$work"
git init -q upstream
git -C upstream fetch --depth 1 --no-tags https://github.com/renegades43/LocalDevVPN.git "$revision"
[[ $(git -C upstream rev-parse FETCH_HEAD) == "$revision" ]]
mkdir DuoLoop
git -C upstream archive "$revision" | tar -xf - -C DuoLoop
cd DuoLoop
python3 "$root/build/duo/loop/configure.py"
echo "$revision" > BASE_REVISION.txt
tar -czf "$root/DuoLoop-source.tar.gz" -C "$work" DuoLoop
brew install ldid
xcodebuild archive -project LocalDevVPN.xcodeproj -scheme LocalDevVPN \
  -destination 'generic/platform=iOS' -archivePath "$work/Loop.xcarchive" \
  -onlyUsePackageVersionsFromResolvedFile CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
mkdir Payload
app=Payload/DuoLoop.app
ditto "$work/Loop.xcarchive/Products/Applications/LocalDevVPN.app" "$app"
test -s "$app/DuoLoopLicense.txt"
for target in TunnelProv LocalDevVPN; do
  binary="$app/LocalDevVPN"
  if [[ $target == TunnelProv ]]; then binary="$app/PlugIns/TunnelProv.appex/TunnelProv"; fi
  # Ad-hoc entitlement templates only. No developer key or provisioning profile.
  ldid -S"$target/$target.entitlements" "$binary"
  ldid -e "$binary" > "$work/entitlements.plist"
  python3 - "$target/$target.entitlements" "$work/entitlements.plist" <<'PY'
import plistlib, sys
source, packaged = [plistlib.load(open(p, "rb")) for p in sys.argv[1:]]
assert packaged == source
assert packaged["com.apple.developer.networking.networkextension"] == ["packet-tunnel-provider"]
if "LocalDevVPN" in sys.argv[1]:
    assert packaged["com.apple.developer.networking.vpn.api"] == ["allow-vpn"]
print("Verified packet tunnel entitlements for", sys.argv[1])
PY
done
zip -qr "$root/DuoLoop.ipa" Payload
cd "$root"
shasum -a 256 DuoLoop.ipa DuoLoop-source.tar.gz >> SHA256SUMS
