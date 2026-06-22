import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { TransferProgress } from './TransferProgress'

describe('TransferProgress', () => {
  it('shows the file name and percentage complete', () => {
    render(<TransferProgress fileName="movie.mp4" chunksCompleted={3} totalChunks={10} />)
    expect(screen.getByText('movie.mp4')).toBeInTheDocument()
    expect(screen.getByText('30%')).toBeInTheDocument()
    expect(screen.getByRole('progressbar')).toHaveAttribute('aria-valuenow', '30')
  })

  it('shows 100% when complete', () => {
    render(<TransferProgress fileName="movie.mp4" chunksCompleted={10} totalChunks={10} />)
    expect(screen.getByText('100%')).toBeInTheDocument()
  })
})
