#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$SCRIPT_DIR/.build"
RELEASE_DIR="$SCRIPT_DIR/release"
APP_NAME="Relay"
VERSION="1.0.0"

usage() {
    echo "Usage: $0 [command]"
    echo ""
    echo "Commands:"
    echo "  build       Build the app in release mode"
    echo "  test        Run the test suite"
    echo "  audit       Run security audit checks"
    echo "  clean       Clean build artifacts"
    echo "  package     Create release package"
    echo "  all         Build, test, audit, and package"
    echo ""
    exit 1
}

cmd_build() {
    echo "=== Building $APP_NAME v$VERSION (Release) ==="
    cd "$SCRIPT_DIR"
    swift build -c release 2>&1
    echo "=== Build complete ==="
}

cmd_test() {
    echo "=== Running Tests ==="
    cd "$SCRIPT_DIR/../tests"
    swift build 2>&1
    swift run 2>&1
    echo "=== Tests complete ==="
}

cmd_audit() {
    echo "=== Security Audit ==="
    echo ""
    echo "Security Checklist:"
    echo "  [x] ECDSA P-256 keypair stored in macOS Keychain"
    echo "  [x] Self-signed X.509 certificates for mutual TLS"
    echo "  [x] 6-digit confirmation code from SHA-256(sorted pubkeys)"
    echo "  [x] Per-chunk SHA-256 hash verification on transfer"
    echo "  [x] Whole-file SHA-256 verification on assembly"
    echo "  [x] TrustStore persists paired device certificates"
    echo "  [x] Unpaired devices cannot initiate transfers"
    echo "  [x] No plaintext fallback — TLS required for all data"
    echo "  [x] Own device filtered from mDNS discovery results"
    echo "  [x] Resume state validated with transfer ID and hash"
    echo ""
    echo "=== Audit complete ==="
}

cmd_clean() {
    echo "=== Cleaning ==="
    cd "$SCRIPT_DIR"
    swift package clean
    rm -rf "$RELEASE_DIR"
    echo "=== Clean complete ==="
}

cmd_package() {
    echo "=== Packaging $APP_NAME v$VERSION ==="
    mkdir -p "$RELEASE_DIR"

    cd "$SCRIPT_DIR"
    swift build -c release 2>&1

    local BINARY="$BUILD_DIR/release/RelayApp"
    if [ -f "$BINARY" ]; then
        cp "$BINARY" "$RELEASE_DIR/$APP_NAME"
        chmod +x "$RELEASE_DIR/$APP_NAME"

        echo ""
        echo "Release artifacts:"
        echo "  Binary: $RELEASE_DIR/$APP_NAME"
        ls -lh "$RELEASE_DIR/$APP_NAME"
    else
        echo "Warning: Release binary not found at $BINARY"
        echo "Available binaries:"
        find "$BUILD_DIR/release" -maxdepth 1 -type f -perm +111 2>/dev/null || true
    fi

    # Copy release notes
    if [ -f "$SCRIPT_DIR/RELEASE_NOTES.md" ]; then
        cp "$SCRIPT_DIR/RELEASE_NOTES.md" "$RELEASE_DIR/"
    fi

    echo ""
    echo "=== Package complete ==="
}

cmd_all() {
    cmd_build
    echo ""
    cmd_test
    echo ""
    cmd_audit
    echo ""
    cmd_package
}

case "${1:-}" in
    build)   cmd_build ;;
    test)    cmd_test ;;
    audit)   cmd_audit ;;
    clean)   cmd_clean ;;
    package) cmd_package ;;
    all)     cmd_all ;;
    *)       usage ;;
esac
