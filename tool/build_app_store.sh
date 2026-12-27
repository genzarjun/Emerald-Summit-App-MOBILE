#!/bin/bash
# Builds the App Store file (build/ios/ipa/Emerald Summit.ipa) from
# env.release.json, signed for the school's Apple team.
#
#   tool/build_app_store.sh            build only
#   tool/build_app_store.sh --upload   build, then send it to App Store Connect
#
# `flutter build ipa` stops with "Your team has no devices": it wants a
# development profile first, and the school's team has no iPhone registered. So
# this archives unsigned, puts the app's entitlements (push, Sign in with Apple)
# back by hand, and lets the export sign with the App Store profile. Needs Xcode
# signed in to the school's team (Settings > Accounts). Bump `version:` in
# pubspec.yaml first: App Store Connect refuses a build number it has seen.
set -euo pipefail
cd "$(dirname "$0")/.."

team=VLP4K2U3Z4
app_id=org.ehsacademics.summit
out=build/ios/ipa
archive=build/ios/archive/AppStore.xcarchive
destination=export
[ "${1:-}" = "--upload" ] && destination=upload

grep -q '"DEV_LOGIN": *false' env.release.json || {
  echo "env.release.json must have \"DEV_LOGIN\": false" >&2
  exit 1
}

flutter build ios --config-only --release \
  --dart-define-from-file=env.release.json
rm -rf "$archive" "$out"
mkdir -p "$out"
xcodebuild archive -quiet -workspace ios/Runner.xcworkspace -scheme Runner \
  -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$archive" CODE_SIGNING_ALLOWED=NO

# The entitlements Xcode would have signed in, with push set to production.
ent="$out/entitlements.plist"
cp ios/Runner/Runner.entitlements "$ent"
plutil -replace aps-environment -string production "$ent"
plutil -insert application-identifier -string "$team.$app_id" "$ent"
plutil -insert 'com\.apple\.developer\.team-identifier' -string "$team" "$ent"
codesign -f -s - --entitlements "$ent" \
  "$archive/Products/Applications/Runner.app"
rm "$ent"

options="$(mktemp -d)/export.plist"
plutil -create xml1 "$options"
plutil -insert method -string app-store-connect "$options"
plutil -insert teamID -string "$team" "$options"
plutil -insert signingStyle -string automatic "$options"
plutil -insert uploadSymbols -bool true "$options"
plutil -insert manageAppVersionAndBuildNumber -bool false "$options"
plutil -insert destination -string export "$options"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$options" \
  -exportPath "$out" -allowProvisioningUpdates

if [ "$destination" = upload ]; then
  plutil -replace destination -string upload "$options"
  xcodebuild -exportArchive -archivePath "$archive" \
    -exportOptionsPlist "$options" -exportPath "$out/upload" \
    -allowProvisioningUpdates
fi
