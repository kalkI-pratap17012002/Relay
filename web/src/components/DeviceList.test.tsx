import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { DeviceList } from './DeviceList'
import { Platform, type DeviceInfo } from '../proto/relay'

describe('DeviceList', () => {
  it('renders device names and platform, and an offline banner when disconnected', () => {
    const devices: DeviceInfo[] = [
      {
        deviceId: 'a',
        deviceName: 'Pixel 8',
        platform: Platform.PLATFORM_ANDROID,
        capabilities: [],
        protocolVersion: '1.0.0',
        port: 0,
      },
    ]
    render(<DeviceList devices={devices} connectionState="offline" />)
    expect(screen.getByText('Pixel 8')).toBeInTheDocument()
    expect(screen.getByText(/offline/i)).toBeInTheDocument()
  })

  it('renders empty state when no devices are found', () => {
    render(<DeviceList devices={[]} connectionState="open" />)
    expect(screen.getByText(/no devices found/i)).toBeInTheDocument()
  })
})
