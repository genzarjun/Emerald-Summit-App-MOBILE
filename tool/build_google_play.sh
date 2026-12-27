#!/bin/bash
# Builds the Google Play file (build/app/outputs/bundle/release/app-release.aab)
# from env.release.json, signed with the upload key.
#
#   tool/build_google_play.sh
#
# Make the key once with tool/make_upload_key.sh. Bump `version:` in
# pubspec.yaml first: Google Play refuses a build number it has seen.
set -euo pipefail
cd "$(dirname "$0")/.."

out=build/app/outputs/bundle/release/app-release.aab

grep -q '"DEV_LOGIN": *false' env.release.json || {
  echo "env.release.json must have \"DEV_LOGIN\": false" >&2
  exit 1
}
[ -f android/key.properties ] || {
  echo "No upload key yet. Run tool/make_upload_key.sh first." >&2
  exit 1
}

flutter build appbundle --release --dart-define-from-file=env.release.json

signer="$(keytool -printcert -jarfile "$out")"
if ! grep -q 'Owner: CN=Emerald Summit' <<<"$signer"; then
  echo "This build isn't signed with the upload key, so Google Play would refuse it." >&2
  exit 1
fi

echo
echo "Ready to upload: $out ($(sed -n 's/^version: *//p' pubspec.yaml))"
grep -E 'SHA1:' <<<"$signer"
