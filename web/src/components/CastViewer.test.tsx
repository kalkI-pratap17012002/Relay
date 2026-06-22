import { describe, it, expect } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { CastViewer } from './CastViewer'

describe('CastViewer', () => {
  it('renders a video element and sets srcObject from the stream prop', () => {
    const stream = {} as MediaStream
    render(<CastViewer stream={stream} connectionState="connected" />)
    const video = screen.getByTestId('cast-video') as HTMLVideoElement
    expect(video.srcObject).toBe(stream)
  })

  it('shows a connecting indicator when there is no stream yet', () => {
    render(<CastViewer stream={null} connectionState="connecting" />)
    expect(screen.getByText(/connecting/i)).toBeInTheDocument()
  })

  it('clicking the fullscreen button does not throw even without Fullscreen API support', () => {
    render(<CastViewer stream={{} as MediaStream} connectionState="connected" />)
    const button = screen.getByRole('button', { name: /fullscreen/i })
    expect(() => fireEvent.click(button)).not.toThrow()
  })
})
