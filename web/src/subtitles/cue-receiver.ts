import { SubtitleCue } from '../proto/relay'
import type { Channel } from '../transfer/transfer-manager'

export class CueReceiver {
  private readonly cues: SubtitleCue[] = []
  private readonly listeners: Array<(cue: SubtitleCue) => void> = []

  constructor(channel: Channel) {
    channel.onMessage((data) => {
      const cue = SubtitleCue.decode(data)
      this.cues.push(cue)
      for (const listener of this.listeners) listener(cue)
    })
  }

  onCue(listener: (cue: SubtitleCue) => void): void {
    this.listeners.push(listener)
  }

  activeCueAt(timeMs: number): SubtitleCue | undefined {
    return this.cues.find((cue) => timeMs >= cue.startTimeMs && timeMs <= cue.endTimeMs)
  }
}

export function sendCue(channel: Channel, cue: SubtitleCue): void {
  channel.send(SubtitleCue.encode(cue).finish())
}
