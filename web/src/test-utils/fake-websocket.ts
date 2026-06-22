type Listener = (event: unknown) => void

export class FakeWebSocket {
  static instances: FakeWebSocket[] = []
  readyState = 0 // CONNECTING
  sent: (string | ArrayBuffer)[] = []
  private listeners: Record<string, Listener[]> = {}

  constructor(public url: string) {
    FakeWebSocket.instances.push(this)
  }

  addEventListener(type: string, fn: Listener) {
    ;(this.listeners[type] ??= []).push(fn)
  }

  removeEventListener(type: string, fn: Listener) {
    this.listeners[type] = (this.listeners[type] ?? []).filter((f) => f !== fn)
  }

  send(data: string | ArrayBuffer) {
    this.sent.push(data)
  }

  close() {
    this.readyState = 3 // CLOSED
    this.dispatch('close', {})
  }

  // --- test-only helpers ---
  simulateOpen() {
    this.readyState = 1 // OPEN
    this.dispatch('open', {})
  }

  simulateMessage(data: string | ArrayBuffer) {
    this.dispatch('message', { data })
  }

  simulateClose() {
    this.readyState = 3
    this.dispatch('close', {})
  }

  simulateError() {
    this.dispatch('error', {})
  }

  private dispatch(type: string, event: unknown) {
    for (const fn of this.listeners[type] ?? []) fn(event)
  }
}
