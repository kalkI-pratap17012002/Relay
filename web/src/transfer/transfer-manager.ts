import { TransferAck, TransferChunk, TransferManifest, TransferResumeRequest } from '../proto/relay'
import { hashChunk, hashFile } from './chunk-hasher'
import { CHUNK_SIZE } from '../constants'

export interface Channel {
  send(data: Uint8Array): void
  onMessage(handler: (data: Uint8Array) => void): void
}

// relay.proto's transfer messages have no oneof discriminator (unlike
// SignalingMessage), so a single byte tag prefixes every message on the
// channel to disambiguate them at decode time.
export enum MessageTag {
  Manifest = 0,
  Chunk = 1,
  Ack = 2,
  ResumeRequest = 3,
}

export interface TransferProgress {
  transferId: string
  chunksCompleted: number
  totalChunks: number
}

interface SendOptions {
  chunkSize?: number
  onProgress?: (progress: TransferProgress) => void
}

interface ReceiveOptions {
  onProgress?: (progress: TransferProgress) => void
}

function encodeTagged(tag: MessageTag, bytes: Uint8Array): Uint8Array {
  const out = new Uint8Array(bytes.length + 1)
  out[0] = tag
  out.set(bytes, 1)
  return out
}

function bytesEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false
  for (let i = 0; i < a.length; i++) {
    if (a[i] !== b[i]) return false
  }
  return true
}

export async function sendFile(
  channel: Channel,
  file: File,
  transferId: string,
  options: SendOptions = {}
): Promise<void> {
  const chunkSize = options.chunkSize ?? CHUNK_SIZE
  const totalChunks = Math.max(1, Math.ceil(file.size / chunkSize))

  let resumeFromChunk = 0
  let resolveReady: () => void
  const readyPromise = new Promise<void>((resolve) => {
    resolveReady = resolve
  })

  channel.onMessage((data) => {
    if (data[0] === MessageTag.ResumeRequest) {
      resumeFromChunk = TransferResumeRequest.decode(data.slice(1)).resumeFromChunk
      resolveReady()
    }
    // TransferAck messages are informational on the sender side; no action needed.
  })

  const fileHashSha256 = await hashFile(file)
  channel.send(
    encodeTagged(
      MessageTag.Manifest,
      TransferManifest.encode({
        transferId,
        fileName: file.name,
        fileSize: file.size,
        fileHashSha256,
        chunkSize,
        totalChunks,
      }).finish()
    )
  )

  await readyPromise

  const buffer = new Uint8Array(await file.arrayBuffer())
  for (let chunkIndex = resumeFromChunk; chunkIndex < totalChunks; chunkIndex++) {
    const start = chunkIndex * chunkSize
    const end = Math.min(start + chunkSize, buffer.length)
    const data = buffer.slice(start, end)
    const chunkHashSha256 = await hashChunk(data)
    channel.send(
      encodeTagged(
        MessageTag.Chunk,
        TransferChunk.encode({ transferId, chunkIndex, data, chunkHashSha256 }).finish()
      )
    )
    options.onProgress?.({ transferId, chunksCompleted: chunkIndex + 1, totalChunks })
  }
}

export function receiveFile(
  channel: Channel,
  options: ReceiveOptions = {}
): Promise<{ fileName: string; blob: Blob }> {
  return new Promise((resolve, reject) => {
    let manifest: ReturnType<typeof TransferManifest.decode> | undefined
    const chunks = new Map<number, Uint8Array>()

    channel.onMessage((data) => {
      handle(data).catch(reject)
    })

    async function handle(data: Uint8Array): Promise<void> {
      const tag = data[0]
      const payload = data.slice(1)

      if (tag === MessageTag.Manifest) {
        manifest = TransferManifest.decode(payload)
        channel.send(
          encodeTagged(
            MessageTag.ResumeRequest,
            TransferResumeRequest.encode({
              transferId: manifest.transferId,
              resumeFromChunk: 0,
            }).finish()
          )
        )
        return
      }

      if (tag === MessageTag.Chunk && manifest) {
        const chunk = TransferChunk.decode(payload)
        const chunkData = new Uint8Array(chunk.data)
        const expectedHash = await hashChunk(chunkData)
        if (!bytesEqual(expectedHash, chunk.chunkHashSha256)) {
          reject(new Error(`chunk ${chunk.chunkIndex} failed hash verification`))
          return
        }
        chunks.set(chunk.chunkIndex, chunkData)
        channel.send(
          encodeTagged(
            MessageTag.Ack,
            TransferAck.encode({
              transferId: manifest.transferId,
              lastConfirmedChunk: chunk.chunkIndex,
            }).finish()
          )
        )
        options.onProgress?.({
          transferId: manifest.transferId,
          chunksCompleted: chunks.size,
          totalChunks: manifest.totalChunks,
        })

        if (chunks.size === manifest.totalChunks) {
          const ordered: BlobPart[] = []
          for (let i = 0; i < manifest.totalChunks; i++) {
            const part = chunks.get(i)
            if (!part) {
              reject(new Error(`missing chunk ${i} at completion`))
              return
            }
            ordered.push(new Uint8Array(part))
          }
          const blob = new Blob(ordered)
          const wholeFileHash = await hashFile(blob)
          if (!bytesEqual(wholeFileHash, manifest.fileHashSha256)) {
            reject(new Error('whole-file hash verification failed'))
            return
          }
          resolve({ fileName: manifest.fileName, blob })
        }
      }
    }
  })
}
