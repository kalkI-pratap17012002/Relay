import { describe, it, expect, beforeEach } from 'vitest'
import { getStoredThemePreference, setStoredThemePreference, resolveEffectiveTheme } from './theme-store'

beforeEach(() => {
  localStorage.clear()
})

describe('theme-store', () => {
  it('defaults to "system" when nothing has been saved', () => {
    expect(getStoredThemePreference()).toBe('system')
  })

  it('persists an explicit preference across save/load', () => {
    setStoredThemePreference('dark')
    expect(getStoredThemePreference()).toBe('dark')
  })

  it('ignores corrupted stored values and falls back to "system"', () => {
    localStorage.setItem('relay-theme-preference', 'not-a-theme')
    expect(getStoredThemePreference()).toBe('system')
  })
})

describe('resolveEffectiveTheme', () => {
  it('returns the explicit preference when it is "light" or "dark"', () => {
    expect(resolveEffectiveTheme('light', true)).toBe('light')
    expect(resolveEffectiveTheme('dark', false)).toBe('dark')
  })

  it('follows the system preference when set to "system"', () => {
    expect(resolveEffectiveTheme('system', true)).toBe('dark')
    expect(resolveEffectiveTheme('system', false)).toBe('light')
  })
})
