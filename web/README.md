# Relay — Web App

The browser client for Relay: discover nearby devices, transfer files, and cast your screen, all on your local network with no cloud dependency. See [`/protocol/SPEC.md`](../protocol/SPEC.md) for the wire protocol shared with the macOS/iOS/Android apps.

## Running locally (development)

```bash
npm install
npm run dev
```

Opens an HTTPS dev server at `https://localhost:5173` (self-signed cert — your browser will warn on first visit; this is expected and safe to accept for local development). HTTPS is required because WebRTC, `getDisplayMedia`, and the Web Crypto APIs only run in a secure context.

## Running locally (production build, LAN-reachable)

```bash
npm run build
./scripts/start-local.sh
```

`start-local.sh` builds the app, generates a self-signed certificate on first run (cached in `.local-cert/`, gitignored), and serves the production bundle over HTTPS on port 8443 with CSP and other security headers applied. This is the "no cloud, run it on your LAN" mode described in the project thesis.

**Known limitation:** there is no signaling server implementation anywhere in this repo. Every platform's `SignalingClient`/`SignalingRegistryClient` is deliberately unit-tested against a fake transport rather than a live server (see `src/discovery/signaling-registry.ts` and `src/cast/webrtc-client.ts`). This means device discovery, pairing, transfer, and casting will show "offline" / "no devices found" until a real signaling server is built and reachable at `/registry` on the same host. The wire protocol and client-side transport code are complete and spec-compliant; standing up the server itself is future work.

## Testing

```bash
npm test          # run once
npm run test:watch
```

106+ unit/component tests across discovery, pairing/crypto, file transfer, WebRTC cast (sender + receiver), subtitles, and UI. Tests run against fakes for `WebSocket`, `RTCPeerConnection`, and `IndexedDB` (via `fake-indexeddb`) since there's no live signaling server or real browser in this environment — see `src/test-utils/`.

## Linting and type-checking

```bash
npm run lint
npm run build   # tsc -b && vite build && esbuild for the service worker
```

## Deploying to a static host

The production build (`npm run build`) outputs static files in `dist/` deployable to any HTTPS static host:

- **Netlify / Cloudflare Pages** — `public/_headers` is copied into `dist/` automatically and sets the CSP and other security headers.
- **Vercel** — `vercel.json` at the project root configures the same headers.
- **Anything else serving static files over HTTPS** — works as-is; just make sure the host serves `dist/sw.js` with `Content-Type: text/javascript` (most do by default) or the service worker registration will fail in production.

The CSP (`script-src 'self'`, no `unsafe-inline`/`unsafe-eval`) blocks inline-script and `eval`-based XSS vectors. There is no `dangerouslySetInnerHTML`, `innerHTML`, or `eval` anywhere in the app — all dynamic content (device names, file names, subtitle text) is rendered through JSX text interpolation, which React escapes automatically.

## Browser support

See [`COMPATIBILITY.md`](./COMPATIBILITY.md) for the full cross-browser matrix (Chrome/Edge, Firefox, Safari) and known per-browser gaps (`getDisplayMedia` audio capture, `SpeechRecognition`, File System Access API).

## Architecture notes

- No build-time secrets or tokens; nothing sensitive is ever placed in a URL or query parameter.
- All WebRTC media and data channels use DTLS by construction (`RTCPeerConnection` does not support unencrypted transport) — there is nothing to configure here, it's inherent to the API.
- Device identity, pairing certificates, and subtitle/theme preferences are stored in `localStorage`/`IndexedDB`, scoped per-origin by the browser; nothing leaves the device except over the (eventual) local-network signaling/WebRTC connections.
