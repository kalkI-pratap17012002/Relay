#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p src/proto
protoc \
  --plugin=protoc-gen-ts_proto="$(pwd)/node_modules/.bin/protoc-gen-ts_proto" \
  --ts_proto_out=src/proto \
  --ts_proto_opt=esModuleInterop=true,outputClientImpl=false \
  -I ../protocol \
  ../protocol/relay.proto
