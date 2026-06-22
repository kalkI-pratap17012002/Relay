import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { CaptionOverlay } from './CaptionOverlay'
import { DEFAULT_SUBTITLE_SETTINGS } from '../subtitles/subtitle-settings-store'

describe('CaptionOverlay', () => {
  it('renders nothing when there is no active cue', () => {
    const { container } = render(<CaptionOverlay cue={undefined} settings={DEFAULT_SUBTITLE_SETTINGS} />)
    expect(container).toBeEmptyDOMElement()
  })

  it('renders the cue text styled per the subtitle settings', () => {
    render(
      <CaptionOverlay
        cue={{ text: 'Hello captions' }}
        settings={{ fontSize: 32, color: '#00ff00', backgroundOpacity: 0.5, position: 'top' }}
      />
    )
    const caption = screen.getByText('Hello captions')
    expect(caption).toHaveStyle({ fontSize: '32px', color: '#00ff00' })
    expect(caption.className).toContain('top')
  })
})
