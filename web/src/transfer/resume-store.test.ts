import 'fake-indexeddb/auto'
import { describe, it, expect, beforeEach } from 'vitest'
import { ResumeStore } from './resume-store'

beforeEach(async () => {
  await new Promise<void>((resolve, reject) => {
    const req = indexedDB.deleteDatabase('relay-transfer-resume')
    req.onsuccess = () => resolve()
    req.onerror = () => reject(req.error)
  })
})

describe('ResumeStore', () => {
  it('returns undefined for an unknown transfer', async () => {
    const store = new ResumeStore()
    expect(await store.getLastConfirmedChunk('unknown')).toBeUndefined()
  })

  it('saves and retrieves the last confirmed chunk for a transfer', async () => {
    const store = new ResumeStore()
    await store.setLastConfirmedChunk('transfer-1', 5)
    expect(await store.getLastConfirmedChunk('transfer-1')).toBe(5)
  })

  it('clears resume state once a transfer completes', async () => {
    const store = new ResumeStore()
    await store.setLastConfirmedChunk('transfer-1', 5)
    await store.clear('transfer-1')
    expect(await store.getLastConfirmedChunk('transfer-1')).toBeUndefined()
  })
})
