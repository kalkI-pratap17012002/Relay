import { useState } from 'react'
import type { DeviceInfo } from '../proto/relay'
import { CapturePreview } from './CapturePreview'

interface Props {
  devices: DeviceInfo[]
  stream: MediaStream | null
  onStart: (deviceId: string) => void
  onStop: () => void
}

export function CastSender({ devices, stream, onStart, onStop }: Props) {
  const [selectedDeviceId, setSelectedDeviceId] = useState(devices[0]?.deviceId ?? '')

  if (stream) {
    return (
      <div className="cast-sender">
        <CapturePreview stream={stream} />
        <button type="button" onClick={onStop}>
          Stop
        </button>
      </div>
    )
  }

  return (
    <div className="cast-sender">
      <label>
        Cast to
        <select value={selectedDeviceId} onChange={(e) => setSelectedDeviceId(e.target.value)}>
          {devices.map((device) => (
            <option key={device.deviceId} value={device.deviceId}>
              {device.deviceName}
            </option>
          ))}
        </select>
      </label>
      <button
        type="button"
        disabled={!selectedDeviceId}
        onClick={() => onStart(selectedDeviceId)}
      >
        Start Casting
      </button>
    </div>
  )
}
