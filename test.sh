#!/bin/sh
# Builds the tests and runs their parts side by side. Name parts to run only those.
cd "$(dirname "$0")"; swift build -c release --product SelfTest 2>&1 | grep -E "error:" -A3; T=$(mktemp -d); B=.build/release/SelfTest; PARTS="${*:-physics rules stroke link far golf1 golf2 eight nine cut think ladder1 ladder2 ladder3 ladder4}"
for p in $PARTS; do ( nice "$B" $p > "$T/$p" 2>&1; echo $? > "$T/$p.code" ) & done; wait
for p in $PARTS; do echo "== $p"; cat "$T/$p"; done; for p in $PARTS; do [ "$(cat "$T/$p.code")" = 0 ] || exit 1; done
