# SPDX-License-Identifier: GPL-3.0-or-later
# Prefer the SDK tested by the original port. Require Duo support.
for app in /Applications/Xcode_27.1.app /Applications/Xcode_27*.app /Applications/Xcode.app; do
    [[ -d "$app" ]] || continue
    export DEVELOPER_DIR="$app/Contents/Developer"
    sdk=$(xcrun --sdk iphoneos --show-sdk-version)
    if [[ "$sdk" == 27.* ]] && [[ "${sdk#27.}" != 0* ]]; then
        xcodebuild -version
        break
    fi
    unset DEVELOPER_DIR
done
: "${DEVELOPER_DIR:?Need Xcode 27.1 or later in the 27 series}"
