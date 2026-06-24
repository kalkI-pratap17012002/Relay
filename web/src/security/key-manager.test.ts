import 'fake-indexeddb/auto'
import { describe, it, expect, beforeEach } from 'vitest'
import { KeyManager } from './key-manager'

beforeEach(async () => {
  await new Promise<void>((resolve, reject) => {
    const req = indexedDB.deleteDatabase('relay-keys')
    req.onsuccess = () => resolve()
    req.onerror = () => reject(req.error)
  })
})

describe('KeyManager', () => {
  it('generates a non-extractable P-256 keypair on first use and reuses it after', async () => {
    const manager = new KeyManager()
    const pair1 = await manager.getOrCreateKeyPair()
    expect(pair1.privateKey.extractable).toBe(false)
    expect(pair1.publicKey.algorithm.name).toBe('ECDSA')

    const pair2 = await manager.getOrCreateKeyPair()
    const bytes1 = new Uint8Array(await manager.publicKeyBytes())
    const bytes2 = new Uint8Array(await crypto.subtle.exportKey('raw', pair2.publicKey))
    expect(bytes1).toEqual(bytes2)
    expect(bytes1[0]).toBe(0x04) // uncompressed EC point prefix
    expect(bytes1.length).toBe(65) // P-256 raw key: 1 prefix + 32 x + 32 y
  })

  it('persists the keypair across a new KeyManager instance (same IndexedDB)', async () => {
    const manager1 = new KeyManager()
    const bytesA = new Uint8Array(await manager1.publicKeyBytes())

    const manager2 = new KeyManager()
    const bytesB = new Uint8Array(await manager2.publicKeyBytes())
    expect(bytesA).toEqual(bytesB)
  })

  it('signs and the public key verifies the signature', async () => {
    const manager = new KeyManager()
    const data = new TextEncoder().encode('hello relay')
    const signature = await manager.sign(data)
    const { publicKey } = await manager.getOrCreateKeyPair()
    const valid = await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' },
      publicKey,
      signature,
      data
    )
    expect(valid).toBe(true)
  })
})
