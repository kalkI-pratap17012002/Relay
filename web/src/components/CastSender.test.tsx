import { describe, it, expect, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { CastSender } from './CastSender'
import { Platform, type DeviceInfo } from '../proto/relay'

const devices: DeviceInfo[] = [
  { deviceId: 'android-1', deviceName: 'Pixel 8', platform: Platform.PLATFORM_ANDROID, capabilities: [], protocolVersion: '1.0.0', port: 0 },
  { deviceId: 'ios-1', deviceName: 'iPhone', platform: Platform.PLATFORM_IOS, capabilities: [], protocolVersion: '1.0.0', port: 0 },
]

describe('CastSender', () => {
  it('starts a cast to the selected device when Start Casting is clicked', () => {
    const onStart = vi.fn()
    render(<CastSender devices={devices} stream={null} onStart={onStart} onStop={vi.fn()} />)

    fireEvent.change(screen.getByLabelText(/cast to/i), { target: { value: 'ios-1' } })
    fireEvent.click(screen.getByRole('button', { name: /start casting/i }))

    expect(onStart).toHaveBeenCalledWith('ios-1')
  })

  it('shows a preview and Stop button once a stream is active', () => {
    const onStop = vi.fn()
    const stream = {} as MediaStream
    render(<CastSender devices={devices} stream={stream} onStart={vi.fn()} onStop={onStop} />)

    expect(screen.getByTestId('capture-preview-video')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /stop/i }))
    expect(onStop).toHaveBeenCalledOnce()
  })
})
