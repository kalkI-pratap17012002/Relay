import type { SubtitleSettings as SubtitleSettingsType } from '../subtitles/subtitle-settings-store'

interface Props {
  settings: SubtitleSettingsType
  onChange: (settings: SubtitleSettingsType) => void
}

export function SubtitleSettings({ settings, onChange }: Props) {
  return (
    <div className="subtitle-settings">
      <label>
        Font size
        <input
          type="range"
          aria-label="Font size"
          min={12}
          max={48}
          value={settings.fontSize}
          onChange={(e) => onChange({ ...settings, fontSize: Number(e.target.value) })}
        />
      </label>
      <label>
        Color
        <input
          type="color"
          aria-label="Color"
          value={settings.color}
          onChange={(e) => onChange({ ...settings, color: e.target.value })}
        />
      </label>
      <label>
        Background opacity
        <input
          type="range"
          aria-label="Background opacity"
          min={0}
          max={1}
          step={0.1}
          value={settings.backgroundOpacity}
          onChange={(e) => onChange({ ...settings, backgroundOpacity: Number(e.target.value) })}
        />
      </label>
      <label>
        Position
        <select
          aria-label="Position"
          value={settings.position}
          onChange={(e) => onChange({ ...settings, position: e.target.value as 'top' | 'bottom' })}
        >
          <option value="top">Top</option>
          <option value="bottom">Bottom</option>
        </select>
      </label>
    </div>
  )
}
