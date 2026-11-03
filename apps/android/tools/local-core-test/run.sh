#!/usr/bin/env bash
# Compiles :core main + test sources with kotlinc and runs them without Gradle or JUnit.
# The test sources are the same ones Gradle compiles against real JUnit 4 in CI.
#
#   tools/local-core-test/run.sh            # unit tests only
#   CASTLE_SIM=1 tools/local-core-test/run.sh   # also start packages/sim and run the CRP end-to-end test
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ANDROID="$(cd "$HERE/../.." && pwd)"
REPO="$(cd "$ANDROID/../.." && pwd)"
KOTLINC="${KOTLINC:-/opt/tools/kotlinc/bin/kotlinc}"
KLIB="$(dirname "$KOTLINC")/../lib"
OUT="${OUT:-$(mktemp -d)}"
mkdir -p "$OUT/classes"

echo "Compiling core + tests into $OUT/classes"
# kotlin-test.jar (not kotlin-test-junit) keeps kotlin.test on its default asserter: no JUnit needed.
"$KOTLINC" -nowarn -jvm-target 17 \
  -cp "$KLIB/kotlin-test.jar" \
  -d "$OUT/classes" \
  "$ANDROID/core/src/main/kotlin" "$ANDROID/core/src/test/kotlin" "$HERE/stubs" "$HERE/runner" 2>&1 | grep -v '^Picked up' || true
test -f "$OUT/classes/castle/localtest/LocalRunnerKt.class" || { echo "compile failed"; exit 1; }

SIM_PID=""
cleanup() { [ -n "$SIM_PID" ] && kill "$SIM_PID" 2>/dev/null || true; }
trap cleanup EXIT
if [ "${CASTLE_SIM:-0}" = "1" ] && command -v node >/dev/null; then
  PORT="${CASTLE_SIM_PORT:-47690}"
  node "$REPO/packages/sim/bin/castle-sim.mjs" receiver --port "$PORT" --pin 1234 >"$OUT/sim.log" 2>&1 &
  SIM_PID=$!
  for _ in $(seq 1 50); do curl -s "http://127.0.0.1:$PORT/crp/v1/info" >/dev/null 2>&1 && break; sleep 0.1; done
  export CASTLE_SIM_PORT="$PORT"
  echo "Reference receiver (packages/sim) on 127.0.0.1:$PORT"
fi

cd "$ANDROID"
java -cp "$OUT/classes:$KLIB/kotlin-stdlib.jar:$KLIB/kotlin-test.jar" castle.localtest.LocalRunnerKt "$OUT/classes"
