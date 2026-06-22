import type { ConnectionState, IceCandidateLike, PeerConnectionLike } from '../cast/webrtc-client'

export class FakeRTCPeerConnection implements PeerConnectionLike {
  onicecandidate: ((event: { candidate: IceCandidateLike | null }) => void) | null = null
  ontrack: ((event: { streams: MediaStream[] }) => void) | null = null
  onconnectionstatechange: (() => void) | null = null
  connectionState: ConnectionState = 'new'
  remoteDescription: { type: string; sdp: string } | undefined
  localDescription: { type: string; sdp: string } | undefined
  closed = false
  receivedIceCandidates: IceCandidateLike[] = []
  addedTracks: Array<{ track: MediaStreamTrack; stream: MediaStream }> = []
  statsToReturn: Map<string, Record<string, unknown>> = new Map()

  async setRemoteDescription(desc: { type: string; sdp: string }): Promise<void> {
    this.remoteDescription = desc
  }

  async createAnswer(): Promise<{ type: string; sdp: string }> {
    return { type: 'answer', sdp: 'fake-answer-sdp' }
  }

  async createOffer(): Promise<{ type: string; sdp: string }> {
    return { type: 'offer', sdp: 'fake-offer-sdp' }
  }

  async setLocalDescription(desc: { type: string; sdp: string }): Promise<void> {
    this.localDescription = desc
  }

  async addIceCandidate(candidate: IceCandidateLike): Promise<void> {
    this.receivedIceCandidates.push(candidate)
  }

  addTrack(track: MediaStreamTrack, stream: MediaStream): void {
    this.addedTracks.push({ track, stream })
  }

  async getStats(): Promise<Map<string, Record<string, unknown>>> {
    return this.statsToReturn
  }

  close(): void {
    this.closed = true
  }

  // --- test-only helpers ---
  simulateIceCandidate(candidate: IceCandidateLike): void {
    this.onicecandidate?.({ candidate })
  }

  simulateTrack(stream: MediaStream): void {
    this.ontrack?.({ streams: [stream] })
  }

  simulateConnectionStateChange(state: ConnectionState): void {
    this.connectionState = state
    this.onconnectionstatechange?.()
  }
}
