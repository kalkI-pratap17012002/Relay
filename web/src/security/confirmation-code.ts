function compareUnsigned(a: Uint8Array, b: Uint8Array): number {
  const minLength = Math.min(a.length, b.length)
  for (let i = 0; i < minLength; i++) {
    const diff = a[i] - b[i]
    if (diff !== 0) return diff
  }
  return a.length - b.length
}

export async function deriveConfirmationCode(
  localPublicKey: ArrayBuffer | Uint8Array,
  remotePublicKey: ArrayBuffer | Uint8Array
): Promise<string> {
  const local = new Uint8Array(localPublicKey)
  const remote = new Uint8Array(remotePublicKey)
  const [first, second] = compareUnsigned(local, remote) <= 0 ? [local, remote] : [remote, local]

  const combined = new Uint8Array(first.length + second.length)
  combined.set(first, 0)
  combined.set(second, first.length)

  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', combined))
  // Big-endian uint32 from the first 4 bytes, matching the Kotlin/Swift derivation.
  const value = ((digest[0] << 24) | (digest[1] << 16) | (digest[2] << 8) | digest[3]) >>> 0
  const code = value % 1_000_000
  return code.toString().padStart(6, '0')
}
