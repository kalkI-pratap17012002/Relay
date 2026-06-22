import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { ConnectionStatus } from './ConnectionStatus'

describe('ConnectionStatus', () => {
  it.each([
    ['connecting', 'Connecting'],
    ['connected', 'Connected'],
    ['disconnected', 'Reconnecting'],
    ['failed', 'Failed'],
  ] as const)('shows "%s" state as "%s"', (state, label) => {
    render(<ConnectionStatus connectionState={state} />)
    expect(screen.getByText(label)).toBeInTheDocument()
  })

  it('shows bitrate, round-trip time, and packet loss when stats are provided', () => {
    render(
      <ConnectionStatus
        connectionState="connected"
        stats={{ packetsLost: 2, jitterMs: 5, roundTripTimeMs: 45, bitrateKbps: 1200 }}
      />
    )
    expect(screen.getByText(/1200 kbps/)).toBeInTheDocument()
    expect(screen.getByText(/45 ms/)).toBeInTheDocument()
    expect(screen.getByText(/2 lost/)).toBeInTheDocument()
  })
})
