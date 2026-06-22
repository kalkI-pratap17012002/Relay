import { describe, it, expect, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { PairingModal } from './PairingModal'

describe('PairingModal', () => {
  it('shows the confirmation code and calls callbacks on Accept/Reject', () => {
    const onAccept = vi.fn()
    const onReject = vi.fn()
    render(
      <PairingModal
        deviceName="Pixel 8"
        confirmationCode="482913"
        onAccept={onAccept}
        onReject={onReject}
      />
    )
    expect(screen.getByText('482913')).toBeInTheDocument()
    expect(screen.getByText(/Pixel 8/)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /accept/i }))
    expect(onAccept).toHaveBeenCalledOnce()
    fireEvent.click(screen.getByRole('button', { name: /reject/i }))
    expect(onReject).toHaveBeenCalledOnce()
  })
})
