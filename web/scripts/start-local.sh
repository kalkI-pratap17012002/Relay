#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

echo "Building production bundle..."
npm run build

CERT_DIR=".local-cert"
mkdir -p "$CERT_DIR"
if [ ! -f "$CERT_DIR/cert.pem" ] || [ ! -f "$CERT_DIR/key.pem" ]; then
  echo "Generating a self-signed certificate for local HTTPS (one-time)..."
  openssl req -x509 -newkey rsa:2048 -nodes \
    -keyout "$CERT_DIR/key.pem" -out "$CERT_DIR/cert.pem" \
    -days 365 -subj "/CN=localhost" \
    -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"
fi

cat <<'EOF'

NOTE: there is no signaling server implementation anywhere in this repo (a
deliberate scope decision documented in docs/superpowers/plans/ — every
platform's SignalingClient is unit-tested against a fake transport, not a
live server). This script serves only the built web app over local HTTPS.
Device discovery, pairing, transfer, and casting will show as "offline" /
"no devices found" until a real signaling server is built and reachable at
/registry on this same host.

EOF

echo "Starting local HTTPS server..."
exec node scripts/local-server.mjs
