#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"

case "${1:-build}" in
    build)
        echo "==> Building RelayShared..."
        swift build --package-path ../common/shared/RelayShared
        echo "==> Building RelayApp..."
        swift build
        echo "==> Build succeeded."
        ;;
    test)
        echo "==> Testing RelayShared..."
        swift test --package-path ../common/shared/RelayShared
        echo "==> Testing RelayApp..."
        swift test
        echo "==> All tests passed."
        ;;
    clean)
        echo "==> Cleaning..."
        swift package clean
        swift package --package-path ../common/shared/RelayShared clean
        echo "==> Clean complete."
        ;;
    run)
        echo "==> Running RelayApp..."
        swift run RelayApp
        ;;
    *)
        echo "Usage: $0 {build|test|clean|run}"
        exit 1
        ;;
esac
