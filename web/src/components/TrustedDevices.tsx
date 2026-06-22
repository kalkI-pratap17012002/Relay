import type { TrustedDevice } from '../security/trust-store'

interface Props {
  devices: TrustedDevice[]
  onRevoke: (deviceId: string) => void
}

export function TrustedDevices({ devices, onRevoke }: Props) {
  if (devices.length === 0) {
    return <p>No trusted devices</p>
  }
  return (
    <ul className="trusted-devices">
      {devices.map((device) => (
        <li key={device.deviceId}>
          <span>{device.deviceName}</span>
          <button type="button" onClick={() => onRevoke(device.deviceId)}>
            Revoke
          </button>
        </li>
      ))}
    </ul>
  )
}
