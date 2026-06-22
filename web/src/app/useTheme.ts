import { useEffect, useState } from 'react'
import {
  getStoredThemePreference,
  resolveEffectiveTheme,
  setStoredThemePreference,
  type ThemePreference,
} from './theme-store'

export function useTheme() {
  const [preference, setPreferenceState] = useState<ThemePreference>(getStoredThemePreference)
  const [systemPrefersDark, setSystemPrefersDark] = useState(
    () => window.matchMedia('(prefers-color-scheme: dark)').matches
  )

  useEffect(() => {
    const mediaQuery = window.matchMedia('(prefers-color-scheme: dark)')
    const listener = (event: { matches: boolean }) => setSystemPrefersDark(event.matches)
    mediaQuery.addEventListener('change', listener)
    return () => mediaQuery.removeEventListener('change', listener)
  }, [])

  const effectiveTheme = resolveEffectiveTheme(preference, systemPrefersDark)

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', effectiveTheme)
  }, [effectiveTheme])

  function setPreference(next: ThemePreference): void {
    setStoredThemePreference(next)
    setPreferenceState(next)
  }

  return { preference, effectiveTheme, setPreference }
}
