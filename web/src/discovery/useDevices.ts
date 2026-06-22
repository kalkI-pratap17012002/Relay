import { useEffect, useState } from 'react'
import type { DeviceInfo } from '../proto/relay'
import type { ConnectionState, SignalingRegistryClient } from './signaling-registry'

export function useDevices(client: SignalingRegistryClient) {
  const [devices, setDevices] = useState<DeviceInfo[]>([])
  const [connectionState, setConnectionState] = useState<ConnectionState>('connecting')

  useEffect(() => {
    client.onDevicesChanged(setDevices)
    client.onConnectionStateChanged(setConnectionState)
  }, [client])

  return { devices, connectionState }
}
