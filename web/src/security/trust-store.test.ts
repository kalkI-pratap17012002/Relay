import 'fake-indexeddb/auto'
import { describe, it, expect, beforeEach } from 'vitest'
import { TrustStore } from './trust-store'

beforeEach(async () => {
  await new Promise<void>((resolve, reject) => {
    const req = indexedDB.deleteDatabase('relay-trust-store')
    req.onsuccess = () => resolve()
    req.onerror = () => reject(req.error)
  })
})

describe('TrustStore', () => {
  it('starts with no trusted devices', async () => {
    const store = new TrustStore()
    expect(await store.list()).toEqual([])
  })

  it('adds and lists a trusted device', async () => {
    const store = new TrustStore()
    await store.add({
      deviceId: 'android-1',
      deviceName: 'Pixel 8',
      publicKey: new Uint8Array([1, 2, 3]).buffer,
      trustedAt: Date.now(),
    })
    const list = await store.list()
    expect(list).toHaveLength(1)
    expect(list[0].deviceId).toBe('android-1')
  })

  it('reports whether a specific device is trusted', async () => {
    const store = new TrustStore()
    expect(await store.isTrusted('android-1')).toBe(false)
    await store.add({
      deviceId: 'android-1',
      deviceName: 'Pixel 8',
      publicKey: new ArrayBuffer(0),
      trustedAt: Date.now(),
    })
    expect(await store.isTrusted('android-1')).toBe(true)
  })

  it('revokes a trusted device', async () => {
    const store = new TrustStore()
    await store.add({
      deviceId: 'android-1',
      deviceName: 'Pixel 8',
      publicKey: new ArrayBuffer(0),
      trustedAt: Date.now(),
    })
    await store.revoke('android-1')
    expect(await store.isTrusted('android-1')).toBe(false)
    expect(await store.list()).toEqual([])
  })
})
