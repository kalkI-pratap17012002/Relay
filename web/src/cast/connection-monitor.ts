import type { WebRTCClient } from './webrtc-client'

export interface ConnectionStats {
  packetsLost: number
  jitterMs: number
  roundTripTimeMs: number
  bitrateKbps: number
}

type StatsSource = Pick<WebRTCClient, 'getStats'>

export class ConnectionMonitor {
  private lastBytesReceived = 0
  private lastSampleTimeMs: number | undefined

  constructor(
    private readonly client: StatsSource,
    private readonly now: () => number = Date.now
  ) {}

  async sample(): Promise<ConnectionStats> {
    const reports = await this.client.getStats()

    let packetsLost = 0
    let jitterMs = 0
    let roundTripTimeMs = 0
    let bytesReceived = 0

    for (const report of reports.values()) {
      if (report.type === 'inbound-rtp') {
        packetsLost = Number(report.packetsLost ?? 0)
        jitterMs = Number(report.jitter ?? 0) * 1000
        bytesReceived = Number(report.bytesReceived ?? 0)
      }
      if (report.type === 'candidate-pair' && report.state === 'succeeded') {
        roundTripTimeMs = Number(report.currentRoundTripTime ?? 0) * 1000
      }
    }

    const nowMs = this.now()
    let bitrateKbps = 0
    if (this.lastSampleTimeMs !== undefined) {
      const deltaBytes = bytesReceived - this.lastBytesReceived
      const deltaSeconds = (nowMs - this.lastSampleTimeMs) / 1000
      if (deltaSeconds > 0) {
        bitrateKbps = (deltaBytes * 8) / 1000 / deltaSeconds
      }
    }
    this.lastBytesReceived = bytesReceived
    this.lastSampleTimeMs = nowMs

    return { packetsLost, jitterMs, roundTripTimeMs, bitrateKbps }
  }
}
