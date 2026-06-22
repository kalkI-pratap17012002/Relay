export class FakeMediaStreamTrack {
  stopped = false
  constructor(public kind: 'video' | 'audio' = 'video') {}

  stop(): void {
    this.stopped = true
  }
}

export class FakeMediaStream {
  private readonly tracks: FakeMediaStreamTrack[]

  constructor(tracks: FakeMediaStreamTrack[] = [new FakeMediaStreamTrack('video')]) {
    this.tracks = tracks
  }

  getTracks(): FakeMediaStreamTrack[] {
    return this.tracks
  }
}
