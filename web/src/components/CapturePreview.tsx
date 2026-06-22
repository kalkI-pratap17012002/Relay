import { useEffect, useRef } from 'react'

interface Props {
  stream: MediaStream | null
}

export function CapturePreview({ stream }: Props) {
  const videoRef = useRef<HTMLVideoElement>(null)

  useEffect(() => {
    if (videoRef.current) {
      videoRef.current.srcObject = stream
    }
  }, [stream])

  if (!stream) return null

  return (
    <video
      data-testid="capture-preview-video"
      ref={videoRef}
      autoPlay
      playsInline
      muted
      className="capture-preview"
    />
  )
}
