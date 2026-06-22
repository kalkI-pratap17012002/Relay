import { describe, it, expect, beforeEach } from 'vitest'
import { getOrCreateDeviceId } from './device-identity'

beforeEach(() => {
  localStorage.clear()
})

describe('getOrCreateDeviceId', () => {
  it('generates a non-empty id on first call', () => {
    const id = getOrCreateDeviceId()
    expect(id.length).toBeGreaterThan(0)
  })

  it('returns the same id on subsequent calls', () => {
    const first = getOrCreateDeviceId()
    const second = getOrCreateDeviceId()
    expect(second).toBe(first)
  })
})
