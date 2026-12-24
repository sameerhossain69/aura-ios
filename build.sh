#!/usr/bin/env bash
# Builds AURA.ipa for a real iPhone, then uses the app on a simulated one. Runs on any Mac with Xcode.
set -uo pipefail
if ! command -v xcodegen >/dev/null; then
  curl -sSL -o xcodegen.zip https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
  echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  xcodegen.zip" | shasum -a 256 -c || exit 1
  mkdir -p tools && unzip -qo xcodegen.zip -d tools && PATH="$PWD/tools/xcodegen/bin:$PATH"
fi
xcodegen generate && xcodebuild -version || exit 1
xcodebuild -project AURA.xcodeproj -scheme AURA -configuration Release -sdk iphoneos -destination generic/platform=iOS -derivedDataPath out CODE_SIGNING_ALLOWED=NO build > build.log 2>&1
grep -E "error:|\*\* " build.log | sort -u
grep -q "BUILD SUCCEEDED" build.log || exit 1
rm -rf ipa; mkdir -p ipa/Payload && cp -r out/Build/Products/Release-iphoneos/AURA.app ipa/Payload/ && (cd ipa && zip -qry ../AURA.ipa Payload) || exit 1
D=$(xcrun simctl list devices available -j | python3 -c "import json,sys;d=[x for r,l in sorted(json.load(sys.stdin)['devices'].items()) if 'iOS' in r for x in l];print(([x for x in d if x['name']=='iPhone 15 Pro'] or [x for x in d if x['name'].startswith('iPhone') and 'Pro' in x['name'] and 'Max' not in x['name']])[-1]['udid'])")
xcrun simctl boot "$D"; xcrun simctl bootstatus "$D"
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
rm -rf result.xcresult shots
# Another phone to sync with. The simulator is told to trust its certificate; the app has no exception for it.
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=AURA test" -keyout tls.ca.key -out tls.ca 2>/dev/null
openssl req -newkey rsa:2048 -nodes -subj /CN=localhost -keyout tls.key -out tls.csr 2>/dev/null
printf 'subjectAltName=DNS:localhost\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > tls.ext
openssl x509 -req -in tls.csr -CA tls.ca -CAkey tls.ca.key -CAcreateserial -days 30 -extfile tls.ext -out tls.crt 2>/dev/null
xcrun simctl keychain "$D" add-root-cert tls.ca
python3 UITests/other_phone.py tls.crt tls.key > sync.log 2>&1 & other=$!
xcodebuild -project AURA.xcodeproj -scheme AURA -destination "id=$D" -derivedDataPath out -resultBundlePath result.xcresult test > test.log 2>&1
grep -E "error:|passed|failed|\*\* " test.log
# Reminders matter most, so that test runs three more times.
xcodebuild -project AURA.xcodeproj -scheme AURA -destination "id=$D" -derivedDataPath out -only-testing:AURAUITests/PhoneTests/testReminderRingsWithTheAppClosed -test-iterations 3 test > again.log 2>&1
grep -E "error:|Test Case.*(passed|failed)" again.log
kill $other
xcrun simctl spawn "$D" log show --last 60m --style compact --predicate 'process == "AURA" AND (subsystem == "com.apple.CFNetwork" OR subsystem == "com.apple.network" OR category == "UserNotifications")' 2>/dev/null | grep -iE "error|trust|tls|fail|timed|notification" | tail -400 >> sync.log
xcrun xcresulttool export attachments --path result.xcresult --output-path shots
grep -q "TEST SUCCEEDED" test.log && grep -q "TEST SUCCEEDED" again.log
