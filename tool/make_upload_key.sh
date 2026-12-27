#!/bin/bash
# Makes the key that signs every Android upload to Google Play, once.
#
#   tool/make_upload_key.sh
#
# It asks for a password you choose, writes the key to
# ~/Emerald-Summit-Keys/upload-keystore.jks (outside the repo), and saves its
# place and password in android/key.properties, which git ignores and Gradle
# reads. It never replaces a key that is already there.
#
# Keep a copy of the key file and the password somewhere safe, such as a
# password manager. If they are lost, Google can reset the upload key, but that
# takes a few days.
set -euo pipefail
cd "$(dirname "$0")/.."

key="${UPLOAD_KEY_DIR:-$HOME/Emerald-Summit-Keys}/upload-keystore.jks"
props="${UPLOAD_KEY_PROPS:-android/key.properties}"
alias=upload

for f in "$key" "$props"; do
  if [ -e "$f" ]; then
    echo "$f is already there, so nothing was changed." >&2
    exit 1
  fi
done

echo "Choose a password for the upload key: 12 or more letters, numbers or"
echo "symbols, no spaces. Nothing shows while you type."
while :; do
  read -rsp "Password: " KEY_PASSWORD; echo
  if [ "${#KEY_PASSWORD}" -lt 12 ]; then
    echo "That is shorter than 12. Try again."; continue
  fi
  if ! printf '%s' "$KEY_PASSWORD" | LC_ALL=C grep -qE '^[!-~]+$'; then
    echo "Use only plain letters, numbers and symbols, no spaces. Try again."; continue
  fi
  read -rsp "The same password again: " again; echo
  [ "$KEY_PASSWORD" = "$again" ] && break
  echo "Those two don't match. Try again."
done
export KEY_PASSWORD

umask 077
mkdir -p "$(dirname "$key")"
keytool -genkeypair -keystore "$key" -storetype PKCS12 -alias "$alias" \
  -keyalg RSA -keysize 4096 -validity 10000 \
  -dname "CN=Emerald Summit, O=Emerald High School Academic Foundation, L=Dublin, ST=California, C=US" \
  -storepass:env KEY_PASSWORD -keypass:env KEY_PASSWORD 2>/dev/null

# A .properties file reads \ as an escape, so it is doubled.
escaped="$(printf '%s' "$KEY_PASSWORD" | sed 's/\\/\\\\/g')"
{
  printf 'storeFile=%s\n' "$key"
  printf 'keyAlias=%s\n' "$alias"
  printf 'storePassword=%s\n' "$escaped"
  printf 'keyPassword=%s\n' "$escaped"
} > "$props"

echo
echo "Done. Key: $key"
echo "Fingerprints for Google sign-in (not secret):"
keytool -list -v -keystore "$key" -alias "$alias" -storepass:env KEY_PASSWORD 2>/dev/null \
  | grep -E 'SHA1:|SHA256:'
echo
echo "Now save the key file and the password in your password manager."
