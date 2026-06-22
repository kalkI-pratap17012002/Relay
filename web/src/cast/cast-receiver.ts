import type { Channel } from '../transfer/transfer-manager'
import { WebRTCClient, type WebRTCClientOptions } from './webrtc-client'

export class CastReceiver {
  private readonly client: WebRTCClient
  private readonly streamListeners: Array<(stream: MediaStream) => void> = []

  constructor(signaling: Channel, localDeviceId: string, options: WebRTCClientOptions = {}) {
    this.client = new WebRTCClient(signaling, localDeviceId, options)
    this.client.onRemoteTrack((stream) => {
      for (const listener of this.streamListeners) listener(stream)
    })
  }

  onStream(listener: (stream: MediaStream) => void): void {
    this.streamListeners.push(listener)
  }

  stop(): void {
    this.client.close()
  }
}
