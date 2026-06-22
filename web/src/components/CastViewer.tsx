import { useEffect, useRef } from 'react'

export type CastConnectionState = 'connecting' | 'connected' | 'disconnected'

interface Props {
  stream: MediaStream | null
  connectionState: CastConnectionState
}

export function CastViewer({ stream, connectionState }: Props) {
  const videoRef = useRef<HTMLVideoElement>(null)

  useEffect(() => {
    if (videoRef.current) {
      videoRef.current.srcObject = stream
    }
  }, [stream])

  function handleFullscreenToggle() {
    const video = videoRef.current
    if (video && typeof video.requestFullscreen === 'function') {
      void video.requestFullscreen()
    }
  }

  return (
    <div className="cast-viewer">
      {!stream && <p className="cast-viewer__status">{connectionState}…</p>}
      <video data-testid="cast-video" ref={videoRef} autoPlay playsInline muted />
      <button type="button" onClick={handleFullscreenToggle}>
        Fullscreen
      </button>
    </div>
  )
}
