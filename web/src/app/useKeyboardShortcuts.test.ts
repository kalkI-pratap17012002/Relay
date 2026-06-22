import { describe, it, expect, vi } from 'vitest'
import { renderHook } from '@testing-library/react'
import { fireEvent } from '@testing-library/react'
import { useKeyboardShortcuts } from './useKeyboardShortcuts'

describe('useKeyboardShortcuts', () => {
  it('invokes the handler for a Ctrl+K combo', () => {
    const onSearch = vi.fn()
    renderHook(() => useKeyboardShortcuts({ 'mod+k': onSearch }))

    fireEvent.keyDown(window, { key: 'k', ctrlKey: true })

    expect(onSearch).toHaveBeenCalledOnce()
  })

  it('invokes the handler for a plain Escape key', () => {
    const onEscape = vi.fn()
    renderHook(() => useKeyboardShortcuts({ escape: onEscape }))

    fireEvent.keyDown(window, { key: 'Escape' })

    expect(onEscape).toHaveBeenCalledOnce()
  })

  it('does not invoke handlers for unrelated key presses', () => {
    const onSearch = vi.fn()
    renderHook(() => useKeyboardShortcuts({ 'mod+k': onSearch }))

    fireEvent.keyDown(window, { key: 'k' }) // no ctrl/meta
    fireEvent.keyDown(window, { key: 'a', ctrlKey: true })

    expect(onSearch).not.toHaveBeenCalled()
  })

  it('stops listening after unmount', () => {
    const onEscape = vi.fn()
    const { unmount } = renderHook(() => useKeyboardShortcuts({ escape: onEscape }))
    unmount()

    fireEvent.keyDown(window, { key: 'Escape' })

    expect(onEscape).not.toHaveBeenCalled()
  })
})
