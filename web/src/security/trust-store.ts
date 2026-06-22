const DB_NAME = 'relay-trust-store'
const STORE_NAME = 'trusted-devices'

export interface TrustedDevice {
  deviceId: string
  deviceName: string
  publicKey: ArrayBuffer
  trustedAt: number
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, 1)
    request.onupgradeneeded = () => {
      request.result.createObjectStore(STORE_NAME, { keyPath: 'deviceId' })
    }
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  })
}

export class TrustStore {
  async add(device: TrustedDevice): Promise<void> {
    const db = await openDb()
    try {
      await new Promise<void>((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readwrite')
        tx.objectStore(STORE_NAME).put(device)
        tx.oncomplete = () => resolve()
        tx.onerror = () => reject(tx.error)
      })
    } finally {
      db.close()
    }
  }

  async revoke(deviceId: string): Promise<void> {
    const db = await openDb()
    try {
      await new Promise<void>((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readwrite')
        tx.objectStore(STORE_NAME).delete(deviceId)
        tx.oncomplete = () => resolve()
        tx.onerror = () => reject(tx.error)
      })
    } finally {
      db.close()
    }
  }

  async list(): Promise<TrustedDevice[]> {
    const db = await openDb()
    try {
      return await new Promise((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readonly')
        const req = tx.objectStore(STORE_NAME).getAll()
        req.onsuccess = () => resolve(req.result as TrustedDevice[])
        req.onerror = () => reject(req.error)
      })
    } finally {
      db.close()
    }
  }

  async isTrusted(deviceId: string): Promise<boolean> {
    const db = await openDb()
    try {
      return await new Promise((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readonly')
        const req = tx.objectStore(STORE_NAME).get(deviceId)
        req.onsuccess = () => resolve(req.result !== undefined)
        req.onerror = () => reject(req.error)
      })
    } finally {
      db.close()
    }
  }
}
