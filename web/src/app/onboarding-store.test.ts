import { describe, it, expect, beforeEach } from 'vitest'
import { hasSeenOnboarding, markOnboardingSeen } from './onboarding-store'

beforeEach(() => {
  localStorage.clear()
})

describe('onboarding-store', () => {
  it('reports not seen by default', () => {
    expect(hasSeenOnboarding()).toBe(false)
  })

  it('reports seen after being marked', () => {
    markOnboardingSeen()
    expect(hasSeenOnboarding()).toBe(true)
  })
})
