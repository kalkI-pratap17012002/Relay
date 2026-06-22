export interface ParsedCue {
  startTimeMs: number
  endTimeMs: number
  text: string
}

const SRT_TIME_RE = /(\d{2}):(\d{2}):(\d{2}),(\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2}),(\d{3})/
const VTT_TIME_RE = /(?:(\d{2}):)?(\d{2}):(\d{2})\.(\d{3})\s*-->\s*(?:(\d{2}):)?(\d{2}):(\d{2})\.(\d{3})/

function toMs(hours: string | undefined, minutes: string, seconds: string, millis: string): number {
  const h = hours ? parseInt(hours, 10) : 0
  return (
    h * 3_600_000 +
    parseInt(minutes, 10) * 60_000 +
    parseInt(seconds, 10) * 1000 +
    parseInt(millis, 10)
  )
}

export function parseSrt(content: string): ParsedCue[] {
  const blocks = content.replace(/\r\n/g, '\n').split(/\n\n+/).filter((b) => b.trim().length > 0)
  const cues: ParsedCue[] = []

  for (const block of blocks) {
    const lines = block.split('\n')
    const timeLineIndex = lines.findIndex((line) => SRT_TIME_RE.test(line))
    if (timeLineIndex === -1) continue

    const match = SRT_TIME_RE.exec(lines[timeLineIndex])
    if (!match) continue

    const startTimeMs = toMs(match[1], match[2], match[3], match[4])
    const endTimeMs = toMs(match[5], match[6], match[7], match[8])
    const text = lines.slice(timeLineIndex + 1).join('\n').trim()

    cues.push({ startTimeMs, endTimeMs, text })
  }

  return cues
}

export function parseVtt(content: string): ParsedCue[] {
  const withoutHeader = content.replace(/\r\n/g, '\n').replace(/^WEBVTT.*\n/, '')
  const blocks = withoutHeader.split(/\n\n+/).filter((b) => b.trim().length > 0)
  const cues: ParsedCue[] = []

  for (const block of blocks) {
    const lines = block.split('\n')
    const timeLineIndex = lines.findIndex((line) => VTT_TIME_RE.test(line))
    if (timeLineIndex === -1) continue

    const match = VTT_TIME_RE.exec(lines[timeLineIndex])
    if (!match) continue

    const startTimeMs = toMs(match[1], match[2], match[3], match[4])
    const endTimeMs = toMs(match[5], match[6], match[7], match[8])
    const text = lines.slice(timeLineIndex + 1).join('\n').trim()

    cues.push({ startTimeMs, endTimeMs, text })
  }

  return cues
}
