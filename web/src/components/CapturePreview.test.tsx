import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { CapturePreview } from './CapturePreview'

describe('CapturePreview', () => {
  it('binds the stream to the preview video element', () => {
    const stream = {} as MediaStream
    render(<CapturePreview stream={stream} />)
    const video = screen.getByTestId('capture-preview-video') as HTMLVideoElement
    expect(video.srcObject).toBe(stream)
  })

  it('renders nothing when there is no stream', () => {
    render(<CapturePreview stream={null} />)
    expect(screen.queryByTestId('capture-preview-video')).not.toBeInTheDocument()
  })
})
