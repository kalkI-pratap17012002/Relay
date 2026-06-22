import { describe, it, expect, beforeEach } from 'vitest'
import { DEFAULT_SUBTITLE_SETTINGS, loadSubtitleSettings, saveSubtitleSettings } from './subtitle-settings-store'

beforeEach(() => {
  localStorage.clear()
})

describe('subtitle settings store', () => {
  it('returns defaults when nothing has been saved', () => {
    expect(loadSubtitleSettings()).toEqual(DEFAULT_SUBTITLE_SETTINGS)
  })

  it('persists settings across save/load round trip', () => {
    saveSubtitleSettings({ fontSize: 32, color: '#00ff00', backgroundOpacity: 0.8, position: 'top' })
    expect(loadSubtitleSettings()).toEqual({
      fontSize: 32,
      color: '#00ff00',
      backgroundOpacity: 0.8,
      position: 'top',
    })
  })

  it('falls back to defaults when stored data is corrupted', () => {
    localStorage.setItem('relay-subtitle-settings', '{not valid json')
    expect(loadSubtitleSettings()).toEqual(DEFAULT_SUBTITLE_SETTINGS)
  })
})
