import { describe, it, expect, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { Onboarding } from './Onboarding'

describe('Onboarding', () => {
  it('renders a welcome dialog and calls onDismiss when Get Started is clicked', () => {
    const onDismiss = vi.fn()
    render(<Onboarding onDismiss={onDismiss} />)

    expect(screen.getByRole('dialog', { name: /welcome to relay/i })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /get started/i }))

    expect(onDismiss).toHaveBeenCalledOnce()
  })
})
