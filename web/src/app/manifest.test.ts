import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import path from 'node:path'

describe('manifest.json', () => {
  it('is valid JSON with the required PWA fields', () => {
    const manifestPath = path.join(
      path.dirname(fileURLToPath(import.meta.url)),
      '..',
      '..',
      'public',
      'manifest.json'
    )
    const manifest = JSON.parse(readFileSync(manifestPath, 'utf-8'))

    expect(manifest.name).toBe('Relay')
    expect(manifest.display).toBe('standalone')
    expect(Array.isArray(manifest.icons)).toBe(true)
    expect(manifest.icons.length).toBeGreaterThan(0)
  })
})
