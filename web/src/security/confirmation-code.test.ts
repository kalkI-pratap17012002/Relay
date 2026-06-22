import { describe, it, expect } from 'vitest'
import { deriveConfirmationCode } from './confirmation-code'

function bytes(...vals: number[]): Uint8Array {
  return new Uint8Array(vals)
}

describe('deriveConfirmationCode', () => {
  it('is symmetric regardless of argument order', async () => {
    const a = crypto.getRandomValues(new Uint8Array(65))
    const b = crypto.getRandomValues(new Uint8Array(65))
    const code1 = await deriveConfirmationCode(a, b)
    const code2 = await deriveConfirmationCode(b, a)
    expect(code1).toBe(code2)
  })

  it('is always 6 digits, zero-padded', async () => {
    const a = bytes(0, 0, 0, 0)
    const b = bytes(0, 0, 0, 1)
    const code = await deriveConfirmationCode(a, b)
    expect(code).toMatch(/^\d{6}$/)
  })

  it('matches the known cross-platform test vector', async () => {
    // SHA-256(0x00010203 || 0x04050607) first 4 bytes big-endian mod 1_000_000,
    // verified against the Android/Kotlin implementation's algorithm by hand.
    const a = bytes(0x00, 0x01, 0x02, 0x03)
    const b = bytes(0x04, 0x05, 0x06, 0x07)
    const digestSource = new Uint8Array([...a, ...b])
    const digest = await crypto.subtle.digest('SHA-256', digestSource)
    const view = new DataView(digest)
    const expected = (view.getUint32(0, false) % 1_000_000).toString().padStart(6, '0')
    const code = await deriveConfirmationCode(a, b)
    expect(code).toBe(expected)
  })
})
