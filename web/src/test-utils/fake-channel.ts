type MessageHandler = (data: Uint8Array) => void

/**
 * In-memory duplex channel pair simulating a WebRTC data channel (or any
 * binary message transport) between a sender and a receiver, for tests that
 * need two sides to exchange protobuf-encoded messages without a live peer
 * connection.
 */
export class FakeChannelPair {
  readonly sideA: FakeChannel
  readonly sideB: FakeChannel

  constructor() {
    this.sideA = new FakeChannel()
    this.sideB = new FakeChannel()
    this.sideA.peer = this.sideB
    this.sideB.peer = this.sideA
  }
}

export class FakeChannel {
  peer!: FakeChannel
  sent: Uint8Array[] = []
  private handlers: MessageHandler[] = []

  send(data: Uint8Array): void {
    this.sent.push(data)
    for (const handler of this.peer.handlers) handler(data)
  }

  onMessage(handler: MessageHandler): void {
    this.handlers.push(handler)
  }
}
