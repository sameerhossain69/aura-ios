#!/usr/bin/env bash
# Builds AURA.ipa for a real iPhone, then uses the app on a simulated one. Runs on any Mac with Xcode and XcodeGen.
set -uo pipefail
xcodegen generate && xcodebuild -version || exit 1
xcodebuild -project AURA.xcodeproj -scheme AURA -configuration Release -sdk iphoneos -destination generic/platform=iOS -derivedDataPath out CODE_SIGNING_ALLOWED=NO build > build.log 2>&1
grep -E "error:|\*\* " build.log | sort -u
grep -q "BUILD SUCCEEDED" build.log || exit 1
rm -rf ipa; mkdir -p ipa/Payload && cp -r out/Build/Products/Release-iphoneos/AURA.app ipa/Payload/ && (cd ipa && zip -qry ../AURA.ipa Payload) || exit 1
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys;d=[x for r,l in sorted(json.load(sys.stdin)['devices'].items()) if 'iOS' in r for x in l];print(([x for x in d if x['name']=='iPhone 15 Pro'] or [x for x in d if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'Max' not in x['name']])[-1]['udid'])")
xcrun simctl boot "$D"; xcrun simctl bootstatus "$D"
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
rm -rf result.xcresult shots
xcodebuild -project AURA.xcodeproj -scheme AURA -destination "id=$D" -derivedDataPath out -resultBundlePath result.xcresult test > test.log 2>&1
grep -E "error:|passed|failed|\*\* " test.log
xcrun xcresulttool export attachments --path result.xcresult --output-path shots
grep -q "TEST SUCCEEDED" test.log
