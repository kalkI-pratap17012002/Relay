export interface SpeechRecognitionResultLike {
  0: { transcript: string }
  isFinal: boolean
}

export interface SpeechRecognitionLike {
  start(): void
  stop(): void
  onresult: ((event: { results: ArrayLike<SpeechRecognitionResultLike> }) => void) | null
}

export type SpeechRecognitionFactory = () => SpeechRecognitionLike | null

interface SpeechGlobalLike {
  SpeechRecognition?: new () => SpeechRecognitionLike
  webkitSpeechRecognition?: new () => SpeechRecognitionLike
}

export function isSpeechRecognitionSupported(
  globalScope: SpeechGlobalLike = typeof window !== 'undefined' ? (window as unknown as SpeechGlobalLike) : {}
): boolean {
  return Boolean(globalScope.SpeechRecognition ?? globalScope.webkitSpeechRecognition)
}

function defaultFactory(): SpeechRecognitionLike | null {
  const globalScope = typeof window !== 'undefined' ? (window as unknown as SpeechGlobalLike) : {}
  const Ctor = globalScope.SpeechRecognition ?? globalScope.webkitSpeechRecognition
  return Ctor ? new Ctor() : null
}

export class SpeechTranscriber {
  private recognition: SpeechRecognitionLike | null = null
  private readonly listeners: Array<(text: string) => void> = []

  constructor(private readonly factory: SpeechRecognitionFactory = defaultFactory) {}

  start(): boolean {
    const recognition = this.factory()
    if (!recognition) return false

    recognition.onresult = (event) => {
      for (let i = 0; i < event.results.length; i++) {
        const result = event.results[i]
        if (result.isFinal) {
          for (const listener of this.listeners) listener(result[0].transcript)
        }
      }
    }

    recognition.start()
    this.recognition = recognition
    return true
  }

  stop(): void {
    this.recognition?.stop()
    this.recognition = null
  }

  onTranscript(listener: (text: string) => void): void {
    this.listeners.push(listener)
  }
}
