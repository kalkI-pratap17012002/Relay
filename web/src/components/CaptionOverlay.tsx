import type { SubtitleSettings } from '../subtitles/subtitle-settings-store'

interface Props {
  cue: { text: string } | null | undefined
  settings: SubtitleSettings
}

function hexToRgba(hex: string, opacity: number): string {
  const normalized = hex.replace('#', '')
  const r = parseInt(normalized.slice(0, 2), 16)
  const g = parseInt(normalized.slice(2, 4), 16)
  const b = parseInt(normalized.slice(4, 6), 16)
  return `rgba(${r}, ${g}, ${b}, ${opacity})`
}

export function CaptionOverlay({ cue, settings }: Props) {
  if (!cue) return null

  return (
    <div
      className={`caption-overlay caption-overlay--${settings.position}`}
      style={{
        fontSize: `${settings.fontSize}px`,
        color: settings.color,
        backgroundColor: hexToRgba('#000000', settings.backgroundOpacity),
      }}
    >
      {cue.text}
    </div>
  )
}
