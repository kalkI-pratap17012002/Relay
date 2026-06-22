import { describe, it, expect, vi } from 'vitest'
import { FakeChannelPair } from '../test-utils/fake-channel'
import { sendFile, receiveFile, MessageTag } from './transfer-manager'
import { TransferChunk, TransferResumeRequest } from '../proto/relay'

function encodeTagged(tag: MessageTag, bytes: Uint8Array): Uint8Array {
  const out = new Uint8Array(bytes.length + 1)
  out[0] = tag
  out.set(bytes, 1)
  return out
}

describe('sendFile / receiveFile', () => {
  it('transfers a file in chunks and the receiver reassembles matching content', async () => {
    const pair = new FakeChannelPair()
    const content = 'hello world this is relay file transfer content'
    const file = new File([content], 'greeting.txt')

    const receivePromise = receiveFile(pair.sideB)
    await sendFile(pair.sideA, file, 'transfer-1', { chunkSize: 4 })

    const result = await receivePromise
    expect(result.fileName).toBe('greeting.txt')
    const receivedText = await result.blob.text()
    expect(receivedText).toBe(content)
  })

  it('reports per-chunk progress on both sides', async () => {
    const pair = new FakeChannelPair()
    const file = new File(['0123456789ABCDEF'], 'data.bin') // 16 bytes
    const senderProgress = vi.fn()
    const receiverProgress = vi.fn()

    const receivePromise = receiveFile(pair.sideB, { onProgress: receiverProgress })
    await sendFile(pair.sideA, file, 'transfer-2', { chunkSize: 4, onProgress: senderProgress })
    await receivePromise

    expect(senderProgress).toHaveBeenCalledWith({
      transferId: 'transfer-2',
      chunksCompleted: 4,
      totalChunks: 4,
    })
    expect(receiverProgress).toHaveBeenCalledWith({
      transferId: 'transfer-2',
      chunksCompleted: 4,
      totalChunks: 4,
    })
  })

  it('resumes from the chunk index requested by the receiver, skipping earlier chunks', async () => {
    const pair = new FakeChannelPair()
    const file = new File(['0123456789ABCDEF'], 'data.bin') // 16 bytes, 4 chunks of 4

    const sendComplete = sendFile(pair.sideA, file, 'transfer-3', { chunkSize: 4 })

    // Receiver replies with a resume request instead of starting from 0,
    // simulating reconnection after already having chunks 0-1.
    pair.sideB.send(
      encodeTagged(
        MessageTag.ResumeRequest,
        TransferResumeRequest.encode({ transferId: 'transfer-3', resumeFromChunk: 2 }).finish()
      )
    )
    await sendComplete

    const chunkIndices = pair.sideA.sent
      .filter((bytes) => bytes[0] === MessageTag.Chunk)
      .map((bytes) => TransferChunk.decode(bytes.slice(1)).chunkIndex)
    expect(chunkIndices).toEqual([2, 3])
  })
})
