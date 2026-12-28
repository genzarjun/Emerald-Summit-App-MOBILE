#!/bin/bash
# Makes the key that signs every Android upload to Google Play, once.
#
#   tool/make_upload_key.sh
#
# It makes up a random password, which is never shown, and saves three things:
#   ~/Emerald-Summit-Keys/upload-keystore.jks   the key, outside the repo
#   your Mac's Keychain                         the password, as
#                                               "Emerald Summit upload key"
#   android/key.properties                      both, for Gradle; git ignores it
# It never replaces a key that is already there.
#
# Keep a copy of the key file and the password somewhere other than this Mac. If
# they are lost, Google can reset the upload key, but that takes a few days.
set -euo pipefail
cd "$(dirname "$0")/.."

key="${UPLOAD_KEY_DIR:-$HOME/Emerald-Summit-Keys}/upload-keystore.jks"
props="${UPLOAD_KEY_PROPS:-android/key.properties}"
item="${UPLOAD_KEY_ITEM:-Emerald Summit upload key}"
alias=upload

for f in "$key" "$props"; do
  if [ -e "$f" ]; then
    echo "$f is already there, so nothing was changed." >&2
    exit 1
  fi
done
if security find-generic-password -s "$item" >/dev/null 2>&1; then
  echo "The Keychain already has \"$item\", so nothing was changed." >&2
  exit 1
fi

KEY_PASSWORD="$(openssl rand -hex 24)"
export KEY_PASSWORD

# The Keychain first: a key whose password was lost is no use. Through stdin,
# so the password isn't in the list of running commands.
printf 'add-generic-password -a "%s" -s "%s" -w "%s"\n' "$alias" "$item" "$KEY_PASSWORD" \
  | security -i
[ "$(security find-generic-password -s "$item" -w)" = "$KEY_PASSWORD" ] || {
  echo "The password didn't save to the Keychain, so no key was made." >&2
  exit 1
}

umask 077
mkdir -p "$(dirname "$key")"
keytool -genkeypair -keystore "$key" -storetype PKCS12 -alias "$alias" \
  -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "CN=Emerald Summit, O=Emerald High School Academic Foundation, L=Dublin, ST=California, C=US" \
  -storepass:env KEY_PASSWORD -keypass:env KEY_PASSWORD 2>/dev/null

{
  printf 'storeFile=%s\n' "$key"
  printf 'keyAlias=%s\n' "$alias"
  printf 'storePassword=%s\n' "$KEY_PASSWORD"
  printf 'keyPassword=%s\n' "$KEY_PASSWORD"
} > "$props"

echo "Done. Key: $key"
echo "Password: Keychain Access, \"$item\""
echo "Fingerprints for Google sign-in (not secret):"
keytool -list -v -keystore "$key" -alias "$alias" -storepass:env KEY_PASSWORD 2>/dev/null \
  | grep -E 'SHA1:|SHA256:'
