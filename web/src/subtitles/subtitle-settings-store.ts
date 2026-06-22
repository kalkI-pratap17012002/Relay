const STORAGE_KEY = 'relay-subtitle-settings'

export interface SubtitleSettings {
  fontSize: number
  color: string
  backgroundOpacity: number
  position: 'top' | 'bottom'
}

export const DEFAULT_SUBTITLE_SETTINGS: SubtitleSettings = {
  fontSize: 24,
  color: '#ffffff',
  backgroundOpacity: 0.6,
  position: 'bottom',
}

export function loadSubtitleSettings(): SubtitleSettings {
  const raw = localStorage.getItem(STORAGE_KEY)
  if (!raw) return DEFAULT_SUBTITLE_SETTINGS
  try {
    return { ...DEFAULT_SUBTITLE_SETTINGS, ...JSON.parse(raw) }
  } catch {
    return DEFAULT_SUBTITLE_SETTINGS
  }
}

export function saveSubtitleSettings(settings: SubtitleSettings): void {
  localStorage.setItem(STORAGE_KEY, JSON.stringify(settings))
}
