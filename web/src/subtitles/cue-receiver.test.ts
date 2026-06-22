import { describe, it, expect, vi } from 'vitest'
import { FakeChannelPair } from '../test-utils/fake-channel'
import { CueReceiver, sendCue } from './cue-receiver'
import { SubtitleCue } from '../proto/relay'

describe('CueReceiver', () => {
  it('decodes incoming SubtitleCue messages and notifies onCue listeners', () => {
    const pair = new FakeChannelPair()
    const receiver = new CueReceiver(pair.sideB)
    const onCue = vi.fn()
    receiver.onCue(onCue)

    pair.sideA.send(
      SubtitleCue.encode({ startTimeMs: 1000, endTimeMs: 3000, text: 'Hello', language: 'en' }).finish()
    )

    expect(onCue).toHaveBeenCalledWith({ startTimeMs: 1000, endTimeMs: 3000, text: 'Hello', language: 'en' })
  })

  it('activeCueAt returns the cue whose time range contains the given timestamp', () => {
    const pair = new FakeChannelPair()
    const receiver = new CueReceiver(pair.sideB)
    pair.sideA.send(
      SubtitleCue.encode({ startTimeMs: 1000, endTimeMs: 3000, text: 'First', language: 'en' }).finish()
    )
    pair.sideA.send(
      SubtitleCue.encode({ startTimeMs: 4000, endTimeMs: 6000, text: 'Second', language: 'en' }).finish()
    )

    expect(receiver.activeCueAt(2000)?.text).toBe('First')
    expect(receiver.activeCueAt(5000)?.text).toBe('Second')
    expect(receiver.activeCueAt(3500)).toBeUndefined()
  })
})

describe('sendCue', () => {
  it('encodes and sends a SubtitleCue message on the channel', () => {
    const pair = new FakeChannelPair()
    sendCue(pair.sideA, { startTimeMs: 100, endTimeMs: 200, text: 'Sent', language: 'en' })

    const decoded = SubtitleCue.decode(pair.sideA.sent[0])
    expect(decoded).toEqual({ startTimeMs: 100, endTimeMs: 200, text: 'Sent', language: 'en' })
  })
})
