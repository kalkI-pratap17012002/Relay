import { SignalingMessage } from '../proto/relay'
import type { Channel } from '../transfer/transfer-manager'

export interface IceCandidateLike {
  candidate: string
  sdpMid: string
  sdpMLineIndex: number
}

export interface SessionDescriptionLike {
  type: string
  sdp: string
}

// Narrow interface covering only what WebRTCClient needs, so tests can
// supply a fake without conforming to the full (much larger) DOM
// RTCPeerConnection interface, and so this module has no hard runtime
// dependency on a browser global.
export interface PeerConnectionLike {
  onicecandidate: ((event: { candidate: IceCandidateLike | null }) => void) | null
  ontrack: ((event: { streams: MediaStream[] }) => void) | null
  setRemoteDescription(description: SessionDescriptionLike): Promise<void>
  createAnswer(): Promise<SessionDescriptionLike>
  setLocalDescription(description: SessionDescriptionLike): Promise<void>
  addIceCandidate(candidate: IceCandidateLike): Promise<void>
  close(): void
}

export type PeerConnectionFactory = () => PeerConnectionLike

export interface WebRTCClientOptions {
  peerConnectionFactory?: PeerConnectionFactory
}

function defaultPeerConnectionFactory(): PeerConnectionLike {
  return new RTCPeerConnection() as unknown as PeerConnectionLike
}

export class WebRTCClient {
  private readonly pc: PeerConnectionLike
  private remoteDeviceId: string | undefined
  private readonly trackListeners: Array<(stream: MediaStream) => void> = []

  constructor(
    private readonly signaling: Channel,
    private readonly localDeviceId: string,
    options: WebRTCClientOptions = {}
  ) {
    const factory = options.peerConnectionFactory ?? defaultPeerConnectionFactory
    this.pc = factory()

    this.pc.onicecandidate = (event) => {
      if (!event.candidate) return
      this.sendSignaling({
        ice: {
          candidate: event.candidate.candidate,
          sdpMid: event.candidate.sdpMid,
          sdpMlineIndex: event.candidate.sdpMLineIndex,
        },
      })
    }

    this.pc.ontrack = (event) => {
      const [stream] = event.streams
      if (!stream) return
      for (const listener of this.trackListeners) listener(stream)
    }

    this.signaling.onMessage((data) => {
      this.handleSignalingMessage(SignalingMessage.decode(data)).catch((error: unknown) => {
        console.error('WebRTCClient: failed to handle signaling message', error)
      })
    })
  }

  onRemoteTrack(listener: (stream: MediaStream) => void): void {
    this.trackListeners.push(listener)
  }

  close(): void {
    this.pc.close()
  }

  private async handleSignalingMessage(message: SignalingMessage): Promise<void> {
    if (message.sdp?.type === 'offer') {
      this.remoteDeviceId = message.fromDeviceId
      await this.pc.setRemoteDescription({ type: 'offer', sdp: message.sdp.sdp })
      const answer = await this.pc.createAnswer()
      await this.pc.setLocalDescription(answer)
      this.sendSignaling({ sdp: { type: answer.type, sdp: answer.sdp } })
      return
    }

    if (message.ice) {
      this.remoteDeviceId ??= message.fromDeviceId
      await this.pc.addIceCandidate({
        candidate: message.ice.candidate,
        sdpMid: message.ice.sdpMid,
        sdpMLineIndex: message.ice.sdpMlineIndex,
      })
    }
  }

  private sendSignaling(payload: Pick<SignalingMessage, 'sdp' | 'ice'>): void {
    if (!this.remoteDeviceId) return
    const message: SignalingMessage = {
      fromDeviceId: this.localDeviceId,
      toDeviceId: this.remoteDeviceId,
      ...payload,
    }
    this.signaling.send(SignalingMessage.encode(message).finish())
  }
}
