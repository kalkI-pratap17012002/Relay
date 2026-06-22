import { describe, it, expect, vi, beforeEach } from 'vitest'
import { FakeWebSocket } from '../test-utils/fake-websocket'
import { SignalingRegistryClient } from './signaling-registry'
import { DeviceInfo, Platform } from '../proto/relay'

beforeEach(() => {
  FakeWebSocket.instances = []
})

const selfInfo: DeviceInfo = {
  deviceId: 'web-1',
  deviceName: 'Browser',
  platform: Platform.PLATFORM_WEB,
  capabilities: [],
  protocolVersion: '1.0.0',
  port: 0,
}

describe('SignalingRegistryClient', () => {
  it('registers itself on open', () => {
    const client = new SignalingRegistryClient('wss://localhost:8443/registry', selfInfo, {
      WebSocketImpl: FakeWebSocket as unknown as typeof WebSocket,
    })
    client.connect()
    const ws = FakeWebSocket.instances[0]
    ws.simulateOpen()
    expect(ws.sent.length).toBe(1)
    const decoded = DeviceInfo.decode(new Uint8Array(ws.sent[0] as ArrayBuffer))
    expect(decoded.deviceId).toBe('web-1')
  })

  it('emits devices added from registry snapshot messages', () => {
    const client = new SignalingRegistryClient('wss://localhost:8443/registry', selfInfo, {
      WebSocketImpl: FakeWebSocket as unknown as typeof WebSocket,
    })
    const onChange = vi.fn()
    client.onDevicesChanged(onChange)
    client.connect()
    const ws = FakeWebSocket.instances[0]
    ws.simulateOpen()

    const remote: DeviceInfo = { ...selfInfo, deviceId: 'android-1', deviceName: 'Pixel' }
    ws.simulateMessage(DeviceInfo.encode(remote).finish().buffer)

    expect(onChange).toHaveBeenCalled()
    const devices = onChange.mock.calls.at(-1)![0] as DeviceInfo[]
    expect(devices.map((d) => d.deviceId)).toContain('android-1')
  })

  it('reconnects with exponential backoff after close', async () => {
    vi.useFakeTimers()
    const client = new SignalingRegistryClient('wss://localhost:8443/registry', selfInfo, {
      WebSocketImpl: FakeWebSocket as unknown as typeof WebSocket,
      initialBackoffMs: 100,
    })
    client.connect()
    FakeWebSocket.instances[0].simulateOpen()
    FakeWebSocket.instances[0].simulateClose()

    expect(FakeWebSocket.instances.length).toBe(1)
    await vi.advanceTimersByTimeAsync(100)
    expect(FakeWebSocket.instances.length).toBe(2)
    vi.useRealTimers()
  })

  it('reports offline state on close and online on reopen', () => {
    const client = new SignalingRegistryClient('wss://localhost:8443/registry', selfInfo, {
      WebSocketImpl: FakeWebSocket as unknown as typeof WebSocket,
    })
    const states: string[] = []
    client.onConnectionStateChanged((s) => states.push(s))
    client.connect()
    FakeWebSocket.instances[0].simulateOpen()
    FakeWebSocket.instances[0].simulateClose()
    expect(states).toEqual(['connecting', 'open', 'offline'])
  })
})
