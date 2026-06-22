import { describe, it, expect, vi } from 'vitest'
import { FakeMediaStream, FakeMediaStreamTrack } from '../test-utils/fake-media-stream'
import { CastSender } from './cast-sender'

function makeClient() {
  return {
    addTrack: vi.fn(),
    createOfferAndSend: vi.fn().mockResolvedValue(undefined),
    close: vi.fn(),
  }
}

describe('CastSender', () => {
  it('captures the display, adds its tracks to the WebRTC client, and sends an offer', async () => {
    const client = makeClient()
    const videoTrack = new FakeMediaStreamTrack('video')
    const stream = new FakeMediaStream([videoTrack])
    const displayMediaSource = { getDisplayMedia: vi.fn().mockResolvedValue(stream) }
    const sender = new CastSender(client, displayMediaSource as never)

    const result = await sender.start('android-1')

    expect(displayMediaSource.getDisplayMedia).toHaveBeenCalledWith({ video: true, audio: false })
    expect(client.addTrack).toHaveBeenCalledWith(videoTrack, stream)
    expect(client.createOfferAndSend).toHaveBeenCalledWith('android-1')
    expect(result).toBe(stream)
  })

  it('requests audio capture when the audio option is set', async () => {
    const client = makeClient()
    const stream = new FakeMediaStream([])
    const displayMediaSource = { getDisplayMedia: vi.fn().mockResolvedValue(stream) }
    const sender = new CastSender(client, displayMediaSource as never)

    await sender.start('android-1', { audio: true })

    expect(displayMediaSource.getDisplayMedia).toHaveBeenCalledWith({ video: true, audio: true })
  })

  it('stops all tracks and closes the client on stop', () => {
    const client = makeClient()
    const track1 = new FakeMediaStreamTrack('video')
    const track2 = new FakeMediaStreamTrack('audio')
    const stream = new FakeMediaStream([track1, track2])
    const sender = new CastSender(client, { getDisplayMedia: vi.fn() } as never)

    sender.stop(stream as never)

    expect(track1.stopped).toBe(true)
    expect(track2.stopped).toBe(true)
    expect(client.close).toHaveBeenCalledOnce()
  })
})
