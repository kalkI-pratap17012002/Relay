import type { KeyManager } from './key-manager'
import { deriveConfirmationCode } from './confirmation-code'
import { PairingRequest, type Platform } from '../proto/relay'

export class PairingHandshake {
  constructor(private readonly keyManager: KeyManager) {}

  async buildPairingRequest(
    deviceId: string,
    deviceName: string,
    platform: Platform
  ): Promise<PairingRequest> {
    const publicKey = new Uint8Array(await this.keyManager.publicKeyBytes())
    return { publicKey, deviceId, deviceName, platform }
  }

  async deriveConfirmationCode(
    localPublicKey: Uint8Array,
    remotePublicKey: Uint8Array
  ): Promise<string> {
    return deriveConfirmationCode(localPublicKey, remotePublicKey)
  }
}
