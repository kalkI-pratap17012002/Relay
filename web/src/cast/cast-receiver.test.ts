import { describe, it, expect, vi } from 'vitest'
import { FakeChannelPair } from '../test-utils/fake-channel'
import { FakeRTCPeerConnection } from '../test-utils/fake-rtc-peer-connection'
import { CastReceiver } from './cast-receiver'

describe('CastReceiver', () => {
  it('invokes onStream when the underlying WebRTC client receives a remote track', () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const receiver = new CastReceiver(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection

    const onStream = vi.fn()
    receiver.onStream(onStream)

    const fakeStream = {} as MediaStream
    pc.simulateTrack(fakeStream)

    expect(onStream).toHaveBeenCalledWith(fakeStream)
  })

  it('closes the underlying peer connection when stopped', () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const receiver = new CastReceiver(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection

    receiver.stop()

    expect(pc.closed).toBe(true)
  })
})
