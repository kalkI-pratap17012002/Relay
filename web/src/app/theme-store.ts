const STORAGE_KEY = 'relay-theme-preference'

export type ThemePreference = 'light' | 'dark' | 'system'
export type EffectiveTheme = 'light' | 'dark'

function isThemePreference(value: string | null): value is ThemePreference {
  return value === 'light' || value === 'dark' || value === 'system'
}

export function getStoredThemePreference(): ThemePreference {
  const raw = localStorage.getItem(STORAGE_KEY)
  return isThemePreference(raw) ? raw : 'system'
}

export function setStoredThemePreference(preference: ThemePreference): void {
  localStorage.setItem(STORAGE_KEY, preference)
}

export function resolveEffectiveTheme(preference: ThemePreference, systemPrefersDark: boolean): EffectiveTheme {
  if (preference === 'system') return systemPrefersDark ? 'dark' : 'light'
  return preference
}
