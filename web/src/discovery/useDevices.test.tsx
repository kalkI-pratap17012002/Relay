import { describe, it, expect, beforeEach } from 'vitest'
import { renderHook, act } from '@testing-library/react'
import { FakeWebSocket } from '../test-utils/fake-websocket'
import { useDevices } from './useDevices'
import { SignalingRegistryClient } from './signaling-registry'
import { Platform, DeviceInfo } from '../proto/relay'

beforeEach(() => {
  FakeWebSocket.instances = []
})

const self: DeviceInfo = {
  deviceId: 'web-1',
  deviceName: 'Browser',
  platform: Platform.PLATFORM_WEB,
  capabilities: [],
  protocolVersion: '1.0.0',
  port: 0,
}

describe('useDevices', () => {
  it('starts empty and offline, then reflects registry updates', () => {
    const client = new SignalingRegistryClient('wss://x/registry', self, {
      WebSocketImpl: FakeWebSocket as unknown as typeof WebSocket,
    })
    const { result } = renderHook(() => useDevices(client))
    expect(result.current.devices).toEqual([])
    expect(result.current.connectionState).toBe('connecting')

    act(() => {
      client.connect()
      FakeWebSocket.instances[0].simulateOpen()
    })
    expect(result.current.connectionState).toBe('open')

    act(() => {
      const remote = { ...self, deviceId: 'ios-1', deviceName: 'iPhone' }
      FakeWebSocket.instances[0].simulateMessage(DeviceInfo.encode(remote).finish().buffer)
    })
    expect(result.current.devices.map((d) => d.deviceId)).toEqual(['ios-1'])
  })
})
