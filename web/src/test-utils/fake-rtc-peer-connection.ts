import type { IceCandidateLike, PeerConnectionLike } from '../cast/webrtc-client'

export class FakeRTCPeerConnection implements PeerConnectionLike {
  onicecandidate: ((event: { candidate: IceCandidateLike | null }) => void) | null = null
  ontrack: ((event: { streams: MediaStream[] }) => void) | null = null
  remoteDescription: { type: string; sdp: string } | undefined
  localDescription: { type: string; sdp: string } | undefined
  closed = false
  receivedIceCandidates: IceCandidateLike[] = []

  async setRemoteDescription(desc: { type: string; sdp: string }): Promise<void> {
    this.remoteDescription = desc
  }

  async createAnswer(): Promise<{ type: string; sdp: string }> {
    return { type: 'answer', sdp: 'fake-answer-sdp' }
  }

  async setLocalDescription(desc: { type: string; sdp: string }): Promise<void> {
    this.localDescription = desc
  }

  async addIceCandidate(candidate: IceCandidateLike): Promise<void> {
    this.receivedIceCandidates.push(candidate)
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
}
