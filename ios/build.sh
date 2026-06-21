#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

echo "=== Building RelayiOS ==="
swift build 2>&1

echo ""
echo "=== Build succeeded ==="
