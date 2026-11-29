#!/usr/bin/env bash
# Type-check/compile the app without Garmin's login-gated device files.
#
# Garmin's real device definitions come from the SDK Manager (needs a Garmin
# account). For a compile-only check, tools/stub-device/ holds a minimal
# hand-written compiler.json for the fenix 7 Pro Solar (260x260 round). That's
# enough for monkeyc to compile and type-check against the full Toybox API.
# It is NOT enough for the simulator. Use the real device files for that.
#
# usage: tools/compile_check.sh [path/to/connectiq-sdk]
set -euo pipefail
SDK="${1:-${CIQ_SDK:-$HOME/ciq/sdk}}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEV="$HOME/.Garmin/ConnectIQ/Devices/fenix7pronowifi"
if [ ! -f "$DEV/simulator.json" ]; then   # don't clobber real device files
  mkdir -p "$DEV"
  cp "$ROOT/tools/stub-device/fenix7pronowifi/compiler.json" "$DEV/"
fi
KEY="$(mktemp -d)/key"
openssl genrsa -out "$KEY.pem" 4096 2>/dev/null
openssl pkcs8 -topk8 -inform PEM -outform DER -in "$KEY.pem" -out "$KEY.der" -nocrypt
mkdir -p "$ROOT/bin"
"$SDK/bin/monkeyc" -f "$ROOT/monkey.jungle" -d fenix7pronowifi -l 3 -w \
  -o "$ROOT/bin/CprHelper-check.prg" -y "$KEY.der" 2>&1 \
  | grep -v -e '^Picked up' -e 'Invalid device id found in the application manifest'
test -f "$ROOT/bin/CprHelper-check.prg"
