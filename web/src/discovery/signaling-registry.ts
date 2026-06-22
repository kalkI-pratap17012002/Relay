import { DeviceInfo } from '../proto/relay'

export type ConnectionState = 'connecting' | 'open' | 'offline'

interface Options {
  WebSocketImpl?: typeof WebSocket
  initialBackoffMs?: number
  maxBackoffMs?: number
}

export class SignalingRegistryClient {
  private ws: WebSocket | null = null
  private devices = new Map<string, DeviceInfo>()
  private deviceListeners: Array<(devices: DeviceInfo[]) => void> = []
  private stateListeners: Array<(state: ConnectionState) => void> = []
  private backoffMs: number
  private readonly initialBackoffMs: number
  private readonly maxBackoffMs: number
  private readonly WebSocketImpl: typeof WebSocket
  private closedByUser = false

  constructor(
    private readonly url: string,
    private readonly self: DeviceInfo,
    options: Options = {}
  ) {
    this.WebSocketImpl = options.WebSocketImpl ?? WebSocket
    this.initialBackoffMs = options.initialBackoffMs ?? 1000
    this.backoffMs = this.initialBackoffMs
    this.maxBackoffMs = options.maxBackoffMs ?? 30_000
  }

  connect(): void {
    this.closedByUser = false
    this.setState('connecting')
    const ws = new this.WebSocketImpl(this.url)
    this.ws = ws
    ws.addEventListener('open', () => {
      this.backoffMs = this.initialBackoffMs
      this.setState('open')
      ws.send(DeviceInfo.encode(this.self).finish())
    })
    ws.addEventListener('message', (event: MessageEvent) => {
      this.handleMessage(event.data)
    })
    ws.addEventListener('close', () => {
      this.devices.clear()
      this.notifyDevices()
      this.setState('offline')
      this.scheduleReconnect()
    })
    ws.addEventListener('error', () => {
      // 'close' follows 'error' for browser WebSocket; no separate handling needed.
    })
  }

  disconnect(): void {
    this.closedByUser = true
    this.ws?.close()
  }

  onDevicesChanged(listener: (devices: DeviceInfo[]) => void): void {
    this.deviceListeners.push(listener)
  }

  onConnectionStateChanged(listener: (state: ConnectionState) => void): void {
    this.stateListeners.push(listener)
  }

  private handleMessage(data: ArrayBuffer | string): void {
    if (typeof data === 'string') return // registry speaks binary protobuf only
    const info = DeviceInfo.decode(new Uint8Array(data))
    if (info.deviceId === this.self.deviceId) return
    this.devices.set(info.deviceId, info)
    this.notifyDevices()
  }

  private scheduleReconnect(): void {
    if (this.closedByUser) return
    const delay = this.backoffMs
    this.backoffMs = Math.min(this.backoffMs * 2, this.maxBackoffMs)
    setTimeout(() => {
      if (!this.closedByUser) this.connect()
    }, delay)
  }

  private notifyDevices(): void {
    const list = Array.from(this.devices.values())
    for (const listener of this.deviceListeners) listener(list)
  }

  private setState(state: ConnectionState): void {
    for (const listener of this.stateListeners) listener(state)
  }
}
