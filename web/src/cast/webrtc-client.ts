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

export interface IceServerLike {
  urls: string | string[]
}

export type ConnectionState =
  | 'new'
  | 'connecting'
  | 'connected'
  | 'disconnected'
  | 'failed'
  | 'closed'

// Narrow interface covering only what WebRTCClient needs, so tests can
// supply a fake without conforming to the full (much larger) DOM
// RTCPeerConnection interface, and so this module has no hard runtime
// dependency on a browser global.
export interface PeerConnectionLike {
  onicecandidate: ((event: { candidate: IceCandidateLike | null }) => void) | null
  ontrack: ((event: { streams: MediaStream[] }) => void) | null
  onconnectionstatechange: (() => void) | null
  connectionState: ConnectionState
  setRemoteDescription(description: SessionDescriptionLike): Promise<void>
  createAnswer(): Promise<SessionDescriptionLike>
  createOffer(): Promise<SessionDescriptionLike>
  setLocalDescription(description: SessionDescriptionLike): Promise<void>
  addIceCandidate(candidate: IceCandidateLike): Promise<void>
  addTrack(track: MediaStreamTrack, stream: MediaStream): void
  getStats(): Promise<Map<string, Record<string, unknown>>>
  close(): void
}

export type PeerConnectionFactory = (config: { iceServers: IceServerLike[] }) => PeerConnectionLike

export interface WebRTCClientOptions {
  peerConnectionFactory?: PeerConnectionFactory
  iceServers?: IceServerLike[]
}

const DEFAULT_ICE_SERVERS: IceServerLike[] = [{ urls: 'stun:stun.l.google.com:19302' }]

function defaultPeerConnectionFactory(config: { iceServers: IceServerLike[] }): PeerConnectionLike {
  return new RTCPeerConnection(config) as unknown as PeerConnectionLike
}

export class WebRTCClient {
  private readonly pc: PeerConnectionLike
  private remoteDeviceId: string | undefined
  private readonly trackListeners: Array<(stream: MediaStream) => void> = []
  private readonly connectionStateListeners: Array<(state: ConnectionState) => void> = []

  constructor(
    private readonly signaling: Channel,
    private readonly localDeviceId: string,
    options: WebRTCClientOptions = {}
  ) {
    const factory = options.peerConnectionFactory ?? defaultPeerConnectionFactory
    this.pc = factory({ iceServers: options.iceServers ?? DEFAULT_ICE_SERVERS })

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

    this.pc.onconnectionstatechange = () => {
      for (const listener of this.connectionStateListeners) listener(this.pc.connectionState)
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

  onConnectionStateChange(listener: (state: ConnectionState) => void): void {
    this.connectionStateListeners.push(listener)
  }

  addTrack(track: MediaStreamTrack, stream: MediaStream): void {
    this.pc.addTrack(track, stream)
  }

  async createOfferAndSend(remoteDeviceId: string): Promise<void> {
    this.remoteDeviceId = remoteDeviceId
    const offer = await this.pc.createOffer()
    await this.pc.setLocalDescription(offer)
    this.sendSignaling({ sdp: { type: offer.type, sdp: offer.sdp } })
  }

  getStats(): Promise<Map<string, Record<string, unknown>>> {
    return this.pc.getStats()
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

    if (message.sdp?.type === 'answer') {
      await this.pc.setRemoteDescription({ type: 'answer', sdp: message.sdp.sdp })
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
