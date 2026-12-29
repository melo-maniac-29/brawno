#!/bin/sh
# Refuses an APK that must not be released: unsigned, signed with a debug key, or signed with another key
# than the expected one. Usage: tool/check_release_apk.sh app.apk [expected-certificate-sha256]
set -eu
apk="$1"
expected="${2:-}"
sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
apksigner=$(find "$sdk/build-tools" -name apksigner | sort -V | tail -1)

report=$("$apksigner" verify --print-certs "$apk") || { echo "Refused: $apk is not signed properly."; exit 1; }
echo "$report"
if echo "$report" | grep -q "CN=Android Debug"; then
  echo "Refused: $apk is signed with a debug key."
  exit 1
fi
if [ -n "$expected" ]; then
  # apksigner prints the fingerprint in lower case without colons.
  expected=$(echo "$expected" | tr -d ': ' | tr 'A-F' 'a-f')
  if ! echo "$report" | grep -q "certificate SHA-256 digest: $expected\$"; then
    echo "Refused: $apk is not signed with the release key."
    exit 1
  fi
fi
