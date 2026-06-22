import { describe, it, expect, vi } from 'vitest'
import { FakeChannelPair } from '../test-utils/fake-channel'
import { FakeRTCPeerConnection } from '../test-utils/fake-rtc-peer-connection'
import { WebRTCClient } from './webrtc-client'
import { SignalingMessage } from '../proto/relay'

function flushMicrotasks(): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, 0))
}

describe('WebRTCClient', () => {
  it('answers an incoming SDP offer and sends the answer back over signaling', async () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })

    pair.sideA.send(
      SignalingMessage.encode({
        fromDeviceId: 'android-1',
        toDeviceId: 'web-1',
        sdp: { type: 'offer', sdp: 'fake-offer-sdp' },
      }).finish()
    )
    await flushMicrotasks()

    const answerMsg = pair.sideB.sent
      .map((bytes) => SignalingMessage.decode(bytes))
      .find((m) => m.sdp?.type === 'answer')
    expect(answerMsg).toBeDefined()
    expect(answerMsg?.fromDeviceId).toBe('web-1')
    expect(answerMsg?.toDeviceId).toBe('android-1')
  })

  it('forwards local ICE candidates to the remote peer over signaling once the remote device is known', async () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection

    pair.sideA.send(
      SignalingMessage.encode({
        fromDeviceId: 'android-1',
        toDeviceId: 'web-1',
        sdp: { type: 'offer', sdp: 'fake-offer-sdp' },
      }).finish()
    )
    await flushMicrotasks()

    pc.simulateIceCandidate({ candidate: 'candidate:1 udp', sdpMid: '0', sdpMLineIndex: 0 })
    await flushMicrotasks()

    const iceMsg = pair.sideB.sent.map((bytes) => SignalingMessage.decode(bytes)).find((m) => m.ice)
    expect(iceMsg?.ice?.candidate).toBe('candidate:1 udp')
    expect(iceMsg?.toDeviceId).toBe('android-1')
  })

  it('relays a received ICE candidate from signaling into the peer connection', async () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection

    pair.sideA.send(
      SignalingMessage.encode({
        fromDeviceId: 'android-1',
        toDeviceId: 'web-1',
        ice: { candidate: 'candidate:2 udp', sdpMid: '0', sdpMlineIndex: 0 },
      }).finish()
    )
    await flushMicrotasks()

    expect(pc.receivedIceCandidates).toEqual([{ candidate: 'candidate:2 udp', sdpMid: '0', sdpMLineIndex: 0 }])
  })

  it('invokes onRemoteTrack listeners with the incoming MediaStream', async () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const client = new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection
    const onTrack = vi.fn()
    client.onRemoteTrack(onTrack)

    const fakeStream = {} as MediaStream
    pc.simulateTrack(fakeStream)

    expect(onTrack).toHaveBeenCalledWith(fakeStream)
  })

  it('creates and sends an SDP offer to a chosen remote device when initiating a cast', async () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const client = new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })

    await client.createOfferAndSend('android-1')

    const offerMsg = pair.sideB.sent
      .map((bytes) => SignalingMessage.decode(bytes))
      .find((m) => m.sdp?.type === 'offer')
    expect(offerMsg?.fromDeviceId).toBe('web-1')
    expect(offerMsg?.toDeviceId).toBe('android-1')
    expect(offerMsg?.sdp?.sdp).toBe('fake-offer-sdp')
  })

  it('completes the connection when an SDP answer arrives for an offer it sent', async () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const client = new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection
    await client.createOfferAndSend('android-1')

    pair.sideA.send(
      SignalingMessage.encode({
        fromDeviceId: 'android-1',
        toDeviceId: 'web-1',
        sdp: { type: 'answer', sdp: 'fake-answer-sdp' },
      }).finish()
    )
    await flushMicrotasks()

    expect(pc.remoteDescription).toEqual({ type: 'answer', sdp: 'fake-answer-sdp' })
  })

  it('forwards addTrack calls to the underlying peer connection', () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const client = new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection
    const stream = {} as MediaStream
    const track = {} as MediaStreamTrack

    client.addTrack(track, stream)

    expect(pc.addedTracks).toEqual([{ track, stream }])
  })

  it('forwards peer connection state changes to onConnectionStateChange listeners', () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const client = new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory })
    const pc = factory.mock.results[0].value as FakeRTCPeerConnection
    const onStateChange = vi.fn()
    client.onConnectionStateChange(onStateChange)

    pc.simulateConnectionStateChange('failed')

    expect(onStateChange).toHaveBeenCalledWith('failed')
  })

  it('passes configured ICE servers through to the peer connection factory', () => {
    const pair = new FakeChannelPair()
    const factory = vi.fn(() => new FakeRTCPeerConnection())
    const iceServers = [{ urls: 'stun:stun.l.google.com:19302' }]
    new WebRTCClient(pair.sideB, 'web-1', { peerConnectionFactory: factory, iceServers })

    expect(factory).toHaveBeenCalledWith({ iceServers })
  })
})
