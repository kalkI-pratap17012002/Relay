import { describe, it, expect, vi } from 'vitest'
import { SpeechTranscriber, isSpeechRecognitionSupported } from './speech-transcriber'

class FakeSpeechRecognition {
  started = false
  stopped = false
  onresult: ((event: { results: ArrayLike<SpeechRecognitionResultLike> }) => void) | null = null

  start(): void {
    this.started = true
  }

  stop(): void {
    this.stopped = true
  }
}

interface SpeechRecognitionResultLike {
  0: { transcript: string }
  isFinal: boolean
}

describe('isSpeechRecognitionSupported', () => {
  it('returns false when neither SpeechRecognition global is present', () => {
    expect(isSpeechRecognitionSupported({})).toBe(false)
  })

  it('returns true when SpeechRecognition is present on the given global', () => {
    expect(isSpeechRecognitionSupported({ SpeechRecognition: FakeSpeechRecognition })).toBe(true)
  })

  it('returns true when only the webkit-prefixed variant is present', () => {
    expect(isSpeechRecognitionSupported({ webkitSpeechRecognition: FakeSpeechRecognition })).toBe(true)
  })
})

describe('SpeechTranscriber', () => {
  it('starts the recognizer created by the factory and returns true', () => {
    const recognition = new FakeSpeechRecognition()
    const transcriber = new SpeechTranscriber(() => recognition)

    const started = transcriber.start()

    expect(started).toBe(true)
    expect(recognition.started).toBe(true)
  })

  it('returns false without throwing when no recognizer is available', () => {
    const transcriber = new SpeechTranscriber(() => null)

    expect(transcriber.start()).toBe(false)
  })

  it('notifies onTranscript listeners only for final results', () => {
    const recognition = new FakeSpeechRecognition()
    const transcriber = new SpeechTranscriber(() => recognition)
    const onTranscript = vi.fn()
    transcriber.onTranscript(onTranscript)
    transcriber.start()

    recognition.onresult?.({
      results: [
        { 0: { transcript: 'partial' }, isFinal: false },
        { 0: { transcript: 'final text' }, isFinal: true },
      ],
    })

    expect(onTranscript).toHaveBeenCalledOnce()
    expect(onTranscript).toHaveBeenCalledWith('final text')
  })

  it('stops the active recognizer', () => {
    const recognition = new FakeSpeechRecognition()
    const transcriber = new SpeechTranscriber(() => recognition)
    transcriber.start()

    transcriber.stop()

    expect(recognition.stopped).toBe(true)
  })
})
