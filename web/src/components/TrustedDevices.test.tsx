import { describe, it, expect, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { TrustedDevices } from './TrustedDevices'

describe('TrustedDevices', () => {
  it('lists trusted devices and revokes on button click', () => {
    const onRevoke = vi.fn()
    render(
      <TrustedDevices
        devices={[{ deviceId: 'a', deviceName: 'Pixel 8', publicKey: new ArrayBuffer(0), trustedAt: 0 }]}
        onRevoke={onRevoke}
      />
    )
    expect(screen.getByText('Pixel 8')).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /revoke/i }))
    expect(onRevoke).toHaveBeenCalledWith('a')
  })

  it('shows an empty state when no devices are trusted', () => {
    render(<TrustedDevices devices={[]} onRevoke={vi.fn()} />)
    expect(screen.getByText(/no trusted devices/i)).toBeInTheDocument()
  })
})
