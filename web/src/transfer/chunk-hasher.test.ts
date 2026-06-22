import { describe, it, expect } from 'vitest'
import { hashChunk, hashFile } from './chunk-hasher'

describe('hashChunk', () => {
  it('computes the SHA-256 hash of a chunk', async () => {
    const chunk = new TextEncoder().encode('hello relay')
    const expected = new Uint8Array(await crypto.subtle.digest('SHA-256', chunk))
    const actual = await hashChunk(chunk)
    expect(actual).toEqual(expected)
  })
})

describe('hashFile', () => {
  it('computes the whole-file SHA-256 hash matching a manual digest', async () => {
    const content = 'a'.repeat(5000)
    const file = new File([content], 'test.txt')
    const expected = new Uint8Array(
      await crypto.subtle.digest('SHA-256', new TextEncoder().encode(content))
    )
    const actual = await hashFile(file)
    expect(actual).toEqual(expected)
  })
})
