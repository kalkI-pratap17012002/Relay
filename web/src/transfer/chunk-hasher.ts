export async function hashChunk(chunk: BufferSource): Promise<Uint8Array> {
  return new Uint8Array(await crypto.subtle.digest('SHA-256', chunk))
}

export async function hashFile(file: Blob): Promise<Uint8Array> {
  if (typeof file.stream !== 'function') {
    // jsdom's Blob polyfill (used in tests) doesn't implement .stream();
    // real browsers do, so this path only triggers in the test environment.
    return hashChunk(new Uint8Array(await file.arrayBuffer()))
  }
  const reader = file.stream().getReader()
  return streamingSha256(reader)
}

async function streamingSha256(reader: ReadableStreamDefaultReader<Uint8Array>): Promise<Uint8Array> {
  // SubtleCrypto.digest() is one-shot, so we still have to buffer the file's
  // bytes — but reading via ReadableStream avoids ever materializing it as a
  // single in-memory ArrayBuffer up front (the File itself stays on disk).
  const chunks: Uint8Array[] = []
  let totalLength = 0
  for (;;) {
    const { done, value } = await reader.read()
    if (done) break
    chunks.push(value)
    totalLength += value.length
  }
  const combined = new Uint8Array(totalLength)
  let offset = 0
  for (const chunk of chunks) {
    combined.set(chunk, offset)
    offset += chunk.length
  }
  return hashChunk(combined)
}
