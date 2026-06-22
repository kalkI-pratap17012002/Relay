import { describe, it, expect } from 'vitest'
import { DeviceInfo, Platform, DeviceCapability } from './relay'

describe('relay.proto generated types', () => {
  it('round-trips DeviceInfo through binary encode/decode', () => {
    const info: DeviceInfo = {
      deviceId: 'web-abc123',
      deviceName: 'Test Browser',
      platform: Platform.PLATFORM_WEB,
      capabilities: [DeviceCapability.CAPABILITY_TRANSFER],
      protocolVersion: '1.0.0',
      port: 0,
    }
    const bytes = DeviceInfo.encode(info).finish()
    const decoded = DeviceInfo.decode(bytes)
    expect(decoded).toEqual(info)
  })
})
