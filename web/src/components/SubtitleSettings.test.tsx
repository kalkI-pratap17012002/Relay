import { describe, it, expect, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { SubtitleSettings } from './SubtitleSettings'
import { DEFAULT_SUBTITLE_SETTINGS } from '../subtitles/subtitle-settings-store'

describe('SubtitleSettings', () => {
  it('calls onChange with an updated font size', () => {
    const onChange = vi.fn()
    render(<SubtitleSettings settings={DEFAULT_SUBTITLE_SETTINGS} onChange={onChange} />)

    fireEvent.change(screen.getByLabelText(/font size/i), { target: { value: '32' } })

    expect(onChange).toHaveBeenCalledWith({ ...DEFAULT_SUBTITLE_SETTINGS, fontSize: 32 })
  })

  it('calls onChange with an updated position', () => {
    const onChange = vi.fn()
    render(<SubtitleSettings settings={DEFAULT_SUBTITLE_SETTINGS} onChange={onChange} />)

    fireEvent.change(screen.getByLabelText(/position/i), { target: { value: 'top' } })

    expect(onChange).toHaveBeenCalledWith({ ...DEFAULT_SUBTITLE_SETTINGS, position: 'top' })
  })

  it('calls onChange with an updated color', () => {
    const onChange = vi.fn()
    render(<SubtitleSettings settings={DEFAULT_SUBTITLE_SETTINGS} onChange={onChange} />)

    fireEvent.change(screen.getByLabelText(/color/i), { target: { value: '#ff0000' } })

    expect(onChange).toHaveBeenCalledWith({ ...DEFAULT_SUBTITLE_SETTINGS, color: '#ff0000' })
  })

  it('calls onChange with an updated background opacity', () => {
    const onChange = vi.fn()
    render(<SubtitleSettings settings={DEFAULT_SUBTITLE_SETTINGS} onChange={onChange} />)

    fireEvent.change(screen.getByLabelText(/opacity/i), { target: { value: '0.9' } })

    expect(onChange).toHaveBeenCalledWith({ ...DEFAULT_SUBTITLE_SETTINGS, backgroundOpacity: 0.9 })
  })
})
