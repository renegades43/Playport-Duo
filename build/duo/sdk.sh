#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Adapted from KevZhi/playport repair-duo.yml (c43d0410).
set -euo pipefail
source build/duo/xcode.sh
for i in {1..90}; do
  gh run download "$GITHUB_RUN_ID" -R "$GITHUB_REPOSITORY" -n "recipient-$GITHUB_RUN_ATTEMPT" -D "$RUNNER_TEMP/pub" && break
  sleep 10
done
test -s "$RUNNER_TEMP/pub/key.pem"
export TRANSFER_KEY=$(openssl rand -hex 32)
printf %s "$TRANSFER_KEY" | openssl pkeyutl -encrypt -pubin -inkey "$RUNNER_TEMP/pub/key.pem" -out key.enc
echo "Exporting iPhoneOS SDK $(xcrun --sdk iphoneos --show-sdk-version) from $(xcrun --sdk iphoneos --show-sdk-path)"

for pair in 'iphoneos iPhoneOS' 'macosx MacOSX'; do
  set -- $pair
  dest="sdk/Developer/Platforms/$2.platform/Developer/SDKs/$2"26.5.sdk
  mkdir -p "$(dirname "$dest")"
  cp -a "$(realpath "$(xcrun --sdk "$1" --show-sdk-path)")" "$dest"
done
tar czf - sdk | openssl enc -aes-256-cbc -salt -pbkdf2 -iter 200000 -pass env:TRANSFER_KEY -out sdk.enc
