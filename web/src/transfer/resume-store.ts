const DB_NAME = 'relay-transfer-resume'
const STORE_NAME = 'resume-state'

interface ResumeRecord {
  transferId: string
  lastConfirmedChunk: number
}

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, 1)
    request.onupgradeneeded = () => {
      request.result.createObjectStore(STORE_NAME, { keyPath: 'transferId' })
    }
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  })
}

export class ResumeStore {
  async setLastConfirmedChunk(transferId: string, chunkIndex: number): Promise<void> {
    const db = await openDb()
    try {
      await new Promise<void>((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readwrite')
        tx.objectStore(STORE_NAME).put({ transferId, lastConfirmedChunk: chunkIndex })
        tx.oncomplete = () => resolve()
        tx.onerror = () => reject(tx.error)
      })
    } finally {
      db.close()
    }
  }

  async getLastConfirmedChunk(transferId: string): Promise<number | undefined> {
    const db = await openDb()
    try {
      return await new Promise<number | undefined>((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readonly')
        const req = tx.objectStore(STORE_NAME).get(transferId)
        req.onsuccess = () => resolve((req.result as ResumeRecord | undefined)?.lastConfirmedChunk)
        req.onerror = () => reject(req.error)
      })
    } finally {
      db.close()
    }
  }

  async clear(transferId: string): Promise<void> {
    const db = await openDb()
    try {
      await new Promise<void>((resolve, reject) => {
        const tx = db.transaction(STORE_NAME, 'readwrite')
        tx.objectStore(STORE_NAME).delete(transferId)
        tx.oncomplete = () => resolve()
        tx.onerror = () => reject(tx.error)
      })
    } finally {
      db.close()
    }
  }
}
