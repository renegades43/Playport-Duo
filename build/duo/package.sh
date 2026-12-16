#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Adapted from KevZhi/playport repair-duo.yml (c43d0410).
set -euo pipefail
source build/duo/xcode.sh
tar xzf staged.tgz
APP="$PWD/app"
export APP
sed -n '/^cat > /,/^EOF$/p; /^for n in KosmicKrisp/,/^done$/p' app/Xcode/sync-staged.sh | bash -e
python3 build/duo/version.py --stamp
brew install xcodegen
cd app/Xcode
echo 'PLAYPORT_BUNDLE_ID = io.github.renegades43.playportduo' > Local.xcconfig
# Pin release mode even when Xcode runs the package manifest in a clean environment.
sed -i '' 's/^let duoXcode = .*/let duoXcode = true/' ../Package.swift
export PLAYPORT_DUO_XCODE=1
xcodegen
xcodebuild -project Playport.xcodeproj -scheme Playport -configuration Release -destination generic/platform=iOS -derivedDataPath "$RUNNER_TEMP/derived" CODE_SIGNING_ALLOWED=NO build
product="$RUNNER_TEMP/derived/Build/Products/Release-iphoneos/S1Probe.app"
test -f "$product/PlugIns/PlayportJIT.appex/PlayportJIT"
test -f "$product/PlugIns/PlayportJIT.appex/playport-universal.js"
test -f "$product/Frameworks/IdeviceFFI.framework/IdeviceFFI"
test -d "$product/Licenses"
test -f "$product/steamclient/steamclient64.dll" || find "$product/steamclient" -name steamclient64.dll | grep -q .
test ! -e "$product/embedded.mobileprovision"
test -s "$product/S1Probe"
cd "$GITHUB_WORKSPACE"
mkdir Payload
ditto "$product" Payload/S1Probe.app
ditto -c -k --keepParent Payload Playport-Duo-unsigned.ipa
unzip -tq Playport-Duo-unsigned.ipa

git archive --format=tar.gz -o Playport-Duo-source.tar.gz HEAD
git rev-parse HEAD > REVISION.txt
shasum -a 256 Playport-Duo-unsigned.ipa Playport-Duo-source.tar.gz > SHA256SUMS
cp app/S1Probe.entitlements Playport-Duo.entitlements
