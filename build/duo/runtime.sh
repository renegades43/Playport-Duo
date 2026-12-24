#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Adapted from KevZhi/playport repair-duo.yml (c43d0410).
set -euo pipefail
for i in {1..180}; do
  gh run download "$GITHUB_RUN_ID" -R "$GITHUB_REPOSITORY" -n "sdk-transfer-$GITHUB_RUN_ATTEMPT" -D /tmp/transfer && break
  sleep 10
done
test -s /tmp/transfer/sdk.enc
set -euo pipefail
TRANSFER_KEY=$(openssl pkeyutl -decrypt -inkey "$RUNNER_TEMP/private.pem" -in /tmp/transfer/key.enc)
export TRANSFER_KEY
openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 -pass env:TRANSFER_KEY -in /tmp/transfer/sdk.enc | tar xzf - -C /tmp/transfer
set -euo pipefail
unset TRANSFER_KEY GH_TOKEN
rm -f "$RUNNER_TEMP/private.pem" /tmp/transfer/{key,sdk}.enc
df -h .
for attempt in 1 2 3; do
  if docker build -t playport-build build/docker; then break; fi
  if [ "$attempt" = 3 ]; then exit 1; fi
  sleep 15
done
docker run --rm -v "$PWD:/w/playport" -v /tmp/transfer/sdk:/w/sdk -w /w/playport playport-build bash -euo pipefail -c '
  chown -R "$(id -u):$(id -g)" /w/playport
  python3 build/docker/sdk-tbd.py /w/sdk
  bash build/docker/llvm-mingw.sh /w/playport/.work/inputs/llvm-mingw
  ./pp setup --llvm-mingw /w/playport/.work/inputs/llvm-mingw --darwin-sdk /w/sdk --usbmux-socket /tmp/playport-ci-usbmux.sock
  # Inputs for the notices first: a bad download must stop the build now, not after two hours.
  python3 build/notices-inputs.py .work/cache
  export PREMAKE5=/w/playport/.work/run/steamapi/gbe/third-party/common/linux/premake-arm/premake5

    ./pp build --variant release --to notices
    for mode in arm64ec wow64; do
      grep -q "TUNE_ARCH:STRING=armv8-a+lse$" .work/run/fex/build-$mode/CMakeCache.txt
    done
    cp .work/run/unix/linktest/libwineserver-ws4.a app/Staged/lib/libwineserver.a
    tar czf staged.tgz app/Staged app/Sources/S1Probe/Runtime app/Sources/WinIOS
  '
