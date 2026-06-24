const DB_NAME = 'relay-keys'
const STORE_NAME = 'keys'
const KEY_RECORD_ID = 'device-identity'

interface StoredKeyPair {
  id: string
  publicKey: CryptoKey
  privateKey: CryptoKey
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, 1)
    request.onupgradeneeded = () => {
      request.result.createObjectStore(STORE_NAME, { keyPath: 'id' })
    }
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  })
}

async function loadStoredKeyPair(): Promise<StoredKeyPair | undefined> {
  const db = await openDb()
  try {
    return await new Promise((resolve, reject) => {
      const tx = db.transaction(STORE_NAME, 'readonly')
      const req = tx.objectStore(STORE_NAME).get(KEY_RECORD_ID)
      req.onsuccess = () => resolve(req.result as StoredKeyPair | undefined)
      req.onerror = () => reject(req.error)
    })
  } finally {
    db.close()
  }
}

async function saveKeyPair(record: StoredKeyPair): Promise<void> {
  const db = await openDb()
  try {
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction(STORE_NAME, 'readwrite')
      tx.objectStore(STORE_NAME).put(record)
      tx.oncomplete = () => resolve()
      tx.onerror = () => reject(tx.error)
    })
  } finally {
    db.close()
  }
}

export class KeyManager {
  private cached: CryptoKeyPair | undefined

  async getOrCreateKeyPair(): Promise<CryptoKeyPair> {
    if (this.cached) return this.cached

    const stored = await loadStoredKeyPair()
    if (stored) {
      this.cached = { publicKey: stored.publicKey, privateKey: stored.privateKey }
      return this.cached
    }

    const keyPair = (await crypto.subtle.generateKey(
      { name: 'ECDSA', namedCurve: 'P-256' },
      false, // non-extractable private key
      ['sign', 'verify']
    )) as CryptoKeyPair
    await saveKeyPair({
      id: KEY_RECORD_ID,
      publicKey: keyPair.publicKey,
      privateKey: keyPair.privateKey,
    })
    this.cached = keyPair
    return keyPair
  }

  async publicKeyBytes(): Promise<ArrayBuffer> {
    const { publicKey } = await this.getOrCreateKeyPair()
    // Raw uncompressed EC point (04 || x || y, 65 bytes for P-256) matches
    // iOS/macOS CryptoKit's x963Representation and Android's raw EC export,
    // so confirmation codes derived from these bytes agree across all platforms.
    return crypto.subtle.exportKey('raw', publicKey)
  }

  async sign(data: BufferSource): Promise<ArrayBuffer> {
    const { privateKey } = await this.getOrCreateKeyPair()
    return crypto.subtle.sign({ name: 'ECDSA', hash: 'SHA-256' }, privateKey, data)
  }
}
