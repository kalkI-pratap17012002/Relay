import { describe, it, expect, vi } from 'vitest'
import { ConnectionMonitor } from './connection-monitor'

function makeClient(stats: Map<string, Record<string, unknown>>) {
  return { getStats: vi.fn().mockResolvedValue(stats) }
}

describe('ConnectionMonitor', () => {
  it('reports packet loss, jitter, and round-trip time from the latest stats snapshot', async () => {
    const stats = new Map<string, Record<string, unknown>>([
      ['inbound-rtp-1', { type: 'inbound-rtp', packetsLost: 3, jitter: 0.012, bytesReceived: 1000 }],
      ['candidate-pair-1', { type: 'candidate-pair', state: 'succeeded', currentRoundTripTime: 0.045 }],
    ])
    const monitor = new ConnectionMonitor(makeClient(stats))

    const result = await monitor.sample()

    expect(result.packetsLost).toBe(3)
    expect(result.jitterMs).toBeCloseTo(12)
    expect(result.roundTripTimeMs).toBeCloseTo(45)
  })

  it('reports zero bitrate on the first sample (no prior baseline)', async () => {
    const stats = new Map<string, Record<string, unknown>>([
      ['inbound-rtp-1', { type: 'inbound-rtp', packetsLost: 0, jitter: 0, bytesReceived: 5000 }],
    ])
    const monitor = new ConnectionMonitor(makeClient(stats))

    const result = await monitor.sample()

    expect(result.bitrateKbps).toBe(0)
  })

  it('computes bitrate from the byte delta between two samples', async () => {
    let now = 0
    const clock = () => now
    const client = {
      getStats: vi
        .fn()
        .mockResolvedValueOnce(
          new Map([['inbound-rtp-1', { type: 'inbound-rtp', packetsLost: 0, jitter: 0, bytesReceived: 0 }]])
        )
        .mockResolvedValueOnce(
          new Map([
            ['inbound-rtp-1', { type: 'inbound-rtp', packetsLost: 0, jitter: 0, bytesReceived: 125_000 }],
          ])
        ),
    }
    const monitor = new ConnectionMonitor(client, clock)

    await monitor.sample()
    now = 1000 // 1 second later
    const result = await monitor.sample()

    // 125,000 bytes over 1s = 1,000,000 bits/s = 1000 kbps
    expect(result.bitrateKbps).toBeCloseTo(1000)
  })
})
