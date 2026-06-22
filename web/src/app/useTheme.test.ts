import { describe, it, expect, beforeEach, vi } from 'vitest'
import { renderHook, act } from '@testing-library/react'
import { useTheme } from './useTheme'

function mockMatchMedia(matches: boolean) {
  const listeners: Array<(e: { matches: boolean }) => void> = []
  const mql = {
    matches,
    addEventListener: (_type: string, listener: (e: { matches: boolean }) => void) => {
      listeners.push(listener)
    },
    removeEventListener: vi.fn(),
  }
  vi.stubGlobal('matchMedia', vi.fn().mockReturnValue(mql))
  return {
    fireChange: (next: boolean) => listeners.forEach((l) => l({ matches: next })),
  }
}

beforeEach(() => {
  localStorage.clear()
  document.documentElement.removeAttribute('data-theme')
})

describe('useTheme', () => {
  it('defaults to following the system preference', () => {
    mockMatchMedia(true)
    const { result } = renderHook(() => useTheme())
    expect(result.current.preference).toBe('system')
    expect(result.current.effectiveTheme).toBe('dark')
  })

  it('applies the effective theme to the document element', () => {
    mockMatchMedia(false)
    renderHook(() => useTheme())
    expect(document.documentElement.getAttribute('data-theme')).toBe('light')
  })

  it('persists an explicit preference and overrides the system preference', () => {
    mockMatchMedia(true)
    const { result } = renderHook(() => useTheme())

    act(() => {
      result.current.setPreference('light')
    })

    expect(result.current.preference).toBe('light')
    expect(result.current.effectiveTheme).toBe('light')
    expect(localStorage.getItem('relay-theme-preference')).toBe('light')
  })

  it('reacts to system preference changes while set to "system"', () => {
    const { fireChange } = mockMatchMedia(false)
    const { result } = renderHook(() => useTheme())
    expect(result.current.effectiveTheme).toBe('light')

    act(() => {
      fireChange(true)
    })

    expect(result.current.effectiveTheme).toBe('dark')
  })
})
