import type { WebRTCClient } from './webrtc-client'

export interface DisplayMediaSource {
  getDisplayMedia(constraints: { video: boolean; audio: boolean }): Promise<MediaStream>
}

export interface StartOptions {
  audio?: boolean
}

type SenderWebRTCClient = Pick<WebRTCClient, 'addTrack' | 'createOfferAndSend' | 'close'>

export class CastSender {
  constructor(
    private readonly client: SenderWebRTCClient,
    private readonly displayMediaSource: DisplayMediaSource = navigator.mediaDevices
  ) {}

  async start(remoteDeviceId: string, options: StartOptions = {}): Promise<MediaStream> {
    const stream = await this.displayMediaSource.getDisplayMedia({
      video: true,
      audio: options.audio ?? false,
    })
    for (const track of stream.getTracks()) {
      this.client.addTrack(track, stream)
    }
    await this.client.createOfferAndSend(remoteDeviceId)
    return stream
  }

  stop(stream: MediaStream): void {
    for (const track of stream.getTracks()) track.stop()
    this.client.close()
  }
}
