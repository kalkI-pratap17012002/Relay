# Accessibility Audit — Relay Web App

Snapshot as of Phase 9. Covers what's verified by component tests today and
what still needs a manual pass with real assistive technology before launch.

## Landmarks and roles in place

- `Layout` — `<aside aria-label="Devices">` (complementary), `<main>`, `<nav aria-label="Primary">` (navigation), giving every page three reachable landmarks.
- `DeviceList` — offline banner uses `role="status"` so reconnect state is announced without stealing focus.
- `PairingModal` — `role="dialog" aria-modal="true"`, with Accept/Reject as real `<button>` elements (keyboard-reachable, correct semantics for screen readers).
- `Onboarding` — `role="dialog" aria-label="Welcome to Relay"`.
- `TransferProgress` — `role="progressbar"` with `aria-valuenow`/`aria-valuemin`/`aria-valuemax`, so assistive tech can read transfer percentage without polling the visual bar.
- `SubtitleSettings` — every control (font size, color, opacity, position) has an associated `<label>`, verified via `getByLabelText` in tests rather than `getByTestId`, which is the same query a screen reader's accessibility tree would resolve.
- `CastSender` / `TransferZone` — file pickers and device selects are wrapped in `<label>` elements rather than placeholder text.

## Keyboard support in place

- `useKeyboardShortcuts` provides global `mod+k` / `escape` style bindings; wired up at the app shell level (not yet bound to specific actions like "focus search" — see gaps).
- All interactive elements built so far are native `<button>`, `<select>`, `<input>`, and `<label>` — no custom click-only `<div>` controls, so native keyboard activation (Enter/Space, Tab order) works without extra ARIA.

## Known gaps (need a manual pass, not yet covered by automated tests)

1. **Focus management on modal open/close.** `PairingModal` and `Onboarding` don't yet trap focus or restore it to the triggering element on dismiss. Needs a focus-trap pass before relying on `role="dialog"` alone.
2. **Color contrast.** `CaptionOverlay` and theme colors haven't been run through a contrast checker (WCAG AA requires 4.5:1 for normal text). The default caption color (`#ffffff` on `rgba(0,0,0,0.6)`) is likely fine; user-customized colors via `SubtitleSettings` have no contrast warning.
3. **Live regions for transfer/cast state changes.** `ConnectionStatus` and `TransferHistory` update visually but aren't wrapped in `aria-live` regions, so a screen reader user won't be notified of a state change (e.g. "Connected" → "Reconnecting") unless they're focused on that element.
4. **Real screen reader pass.** Everything above is inferred from ARIA roles/attributes and `@testing-library`'s accessibility-tree-based queries, which catch missing labels/roles but can't confirm actual VoiceOver/NVDA announcement order or behavior. This needs a manual pass before claiming the Phase 9 test gate ("screen reader can navigate the app and complete core tasks") is met.
5. **Lighthouse accessibility/performance/best-practices scores** haven't been run — this requires a built, served instance in an actual browser, which isn't available in this environment.

## How to close the gaps

- Add a small `useFocusTrap`/`useDialogFocus` hook shared by `PairingModal` and `Onboarding`.
- Run the built app through axe-core or Lighthouse in a real browser once it's deployed or run locally (`npm run build && npm run preview`).
- Wrap `ConnectionStatus` and the offline banner in `<div aria-live="polite">` once the live-update behavior is wired to real `WebRTCClient`/`SignalingRegistryClient` state in the app shell.
