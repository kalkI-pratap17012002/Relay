import 'fake-indexeddb/auto'
import { describe, it, expect, beforeEach } from 'vitest'
import { KeyManager } from './key-manager'
import { PairingHandshake } from './pairing-handshake'
import { Platform } from '../proto/relay'

beforeEach(async () => {
  await new Promise<void>((resolve, reject) => {
    const req = indexedDB.deleteDatabase('relay-keys')
    req.onsuccess = () => resolve()
    req.onerror = () => reject(req.error)
  })
})

describe('PairingHandshake', () => {
  it('builds a PairingRequest carrying the local public key', async () => {
    const handshake = new PairingHandshake(new KeyManager())
    const request = await handshake.buildPairingRequest('web-1', 'Browser', Platform.PLATFORM_WEB)
    expect(request.deviceId).toBe('web-1')
    expect(request.publicKey.length).toBeGreaterThan(0)
  })

  it('derives matching confirmation codes for both sides of a pairing', async () => {
    const localManager = new KeyManager()
    const remotePublicKey = crypto.getRandomValues(new Uint8Array(91))

    const handshake = new PairingHandshake(localManager)
    const localPublicKey = new Uint8Array(await localManager.publicKeyBytes())

    const codeFromLocalView = await handshake.deriveConfirmationCode(localPublicKey, remotePublicKey)
    const codeFromRemoteView = await handshake.deriveConfirmationCode(remotePublicKey, localPublicKey)
    expect(codeFromLocalView).toBe(codeFromRemoteView)
    expect(codeFromLocalView).toMatch(/^\d{6}$/)
  })
})
