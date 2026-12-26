#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
moon version --all
moon fmt --check
moon check --target all --deny-warn
moon test --target all --deny-warn
moon test --target all --release --deny-warn
moon build --target native --release --deny-warn
moon build --target js --release --deny-warn
node tools/parity.mjs
node --test tools/read-trace.test.mjs
node tools/pack.mjs
node tools/scale.mjs
