import type { DeviceInfo } from '../proto/relay'
import { Platform } from '../proto/relay'
import type { ConnectionState } from '../discovery/signaling-registry'

const PLATFORM_LABEL: Record<Platform, string> = {
  [Platform.PLATFORM_UNKNOWN]: 'Unknown',
  [Platform.PLATFORM_MACOS]: 'macOS',
  [Platform.PLATFORM_IOS]: 'iOS',
  [Platform.PLATFORM_ANDROID]: 'Android',
  [Platform.PLATFORM_WEB]: 'Web',
  [Platform.UNRECOGNIZED]: 'Unknown',
}

interface Props {
  devices: DeviceInfo[]
  connectionState: ConnectionState
}

export function DeviceList({ devices, connectionState }: Props) {
  return (
    <div className="device-list">
      {connectionState === 'offline' && (
        <div role="status" className="device-list__offline-banner">
          Offline — attempting to reconnect…
        </div>
      )}
      {devices.length === 0 ? (
        <p className="device-list__empty">No devices found</p>
      ) : (
        <ul>
          {devices.map((device) => (
            <li key={device.deviceId} className="device-list__item">
              <span className="device-list__name">{device.deviceName}</span>
              <span className="device-list__platform">{PLATFORM_LABEL[device.platform]}</span>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
