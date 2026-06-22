import { describe, it, expect, beforeEach, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import App from './App'
import { FakeWebSocket } from './test-utils/fake-websocket'

function mockMatchMedia() {
  vi.stubGlobal(
    'matchMedia',
    vi.fn().mockReturnValue({
      matches: false,
      addEventListener: vi.fn(),
      removeEventListener: vi.fn(),
    })
  )
}

beforeEach(() => {
  localStorage.clear()
  FakeWebSocket.instances = []
  mockMatchMedia()
  vi.stubGlobal('WebSocket', FakeWebSocket)
})

describe('App', () => {
  it('shows onboarding on first run and reveals the main layout after dismissal', () => {
    render(<App />)

    expect(screen.getByRole('dialog', { name: /welcome to relay/i })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: /get started/i }))

    expect(screen.queryByRole('dialog', { name: /welcome to relay/i })).not.toBeInTheDocument()
    expect(screen.getByRole('navigation', { name: /primary/i })).toBeInTheDocument()
  })

  it('skips onboarding on repeat visits', () => {
    localStorage.setItem('relay-onboarding-seen', 'true')
    render(<App />)

    expect(screen.queryByRole('dialog', { name: /welcome to relay/i })).not.toBeInTheDocument()
  })

  it('switches between panels via the bottom navigation', () => {
    localStorage.setItem('relay-onboarding-seen', 'true')
    render(<App />)

    fireEvent.click(screen.getByRole('button', { name: /transfer/i }))
    expect(screen.getByTestId('transfer-drop-zone')).toBeInTheDocument()

    fireEvent.click(screen.getByRole('button', { name: /^cast$/i }))
    expect(screen.getByLabelText(/cast to/i)).toBeInTheDocument()

    fireEvent.click(screen.getByRole('button', { name: /settings/i }))
    expect(screen.getByLabelText(/font size/i)).toBeInTheDocument()
  })

  it('shows the offline device list by default (no live signaling server in this environment)', () => {
    localStorage.setItem('relay-onboarding-seen', 'true')
    render(<App />)

    expect(screen.getByRole('complementary', { name: /devices/i })).toHaveTextContent(/no devices found/i)
  })
})
