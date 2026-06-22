import { useEffect, useState } from 'react'
import './App.css'
import { Layout } from './components/Layout'
import { Onboarding } from './components/Onboarding'
import { DeviceList } from './components/DeviceList'
import { TransferZone } from './components/TransferZone'
import { TransferProgress } from './components/TransferProgress'
import { TransferHistory, type TransferHistoryEntry } from './components/TransferHistory'
import { CastSender } from './components/CastSender'
import { SubtitleSettings } from './components/SubtitleSettings'
import { useTheme } from './app/useTheme'
import { useKeyboardShortcuts } from './app/useKeyboardShortcuts'
import { hasSeenOnboarding, markOnboardingSeen } from './app/onboarding-store'
import { getOrCreateDeviceId } from './app/device-identity'
import {
  loadSubtitleSettings,
  saveSubtitleSettings,
  type SubtitleSettings as SubtitleSettingsType,
} from './subtitles/subtitle-settings-store'
import { SignalingRegistryClient } from './discovery/signaling-registry'
import { useDevices } from './discovery/useDevices'
import { Platform, DeviceCapability } from './proto/relay'

type Panel = 'devices' | 'transfer' | 'cast' | 'settings'

function buildSignalingUrl(): string {
  const protocol = window.location.protocol === 'https:' ? 'wss' : 'ws'
  return `${protocol}://${window.location.host}/registry`
}

function App() {
  useTheme()
  const [showOnboarding, setShowOnboarding] = useState(() => !hasSeenOnboarding())
  const [activePanel, setActivePanel] = useState<Panel>('devices')
  const [pendingFileName, setPendingFileName] = useState<string | null>(null)
  const [transferHistory] = useState<TransferHistoryEntry[]>([])
  const [subtitleSettings, setSubtitleSettings] = useState<SubtitleSettingsType>(loadSubtitleSettings)

  const [registryClient] = useState(
    () =>
      new SignalingRegistryClient(buildSignalingUrl(), {
        deviceId: getOrCreateDeviceId(),
        deviceName: 'This Browser',
        platform: Platform.PLATFORM_WEB,
        capabilities: [DeviceCapability.CAPABILITY_TRANSFER, DeviceCapability.CAPABILITY_CAST_RECEIVE],
        protocolVersion: '1.0.0',
        port: 0,
      })
  )
  const { devices, connectionState } = useDevices(registryClient)

  useEffect(() => {
    registryClient.connect()
    return () => registryClient.disconnect()
  }, [registryClient])

  useKeyboardShortcuts({
    escape: () => setActivePanel('devices'),
  })

  function dismissOnboarding(): void {
    markOnboardingSeen()
    setShowOnboarding(false)
  }

  function handleSubtitleSettingsChange(next: SubtitleSettingsType): void {
    setSubtitleSettings(next)
    saveSubtitleSettings(next)
  }

  if (showOnboarding) {
    return <Onboarding onDismiss={dismissOnboarding} />
  }

  return (
    <Layout
      sidebar={<DeviceList devices={devices} connectionState={connectionState} />}
      bottomNav={
        <>
          <button type="button" onClick={() => setActivePanel('devices')}>
            Devices
          </button>
          <button type="button" onClick={() => setActivePanel('transfer')}>
            Transfer
          </button>
          <button type="button" onClick={() => setActivePanel('cast')}>
            Cast
          </button>
          <button type="button" onClick={() => setActivePanel('settings')}>
            Settings
          </button>
        </>
      }
    >
      {activePanel === 'devices' && (
        <p>Select a device from the sidebar, or pick a panel below to transfer or cast.</p>
      )}

      {activePanel === 'transfer' && (
        <div className="panel panel--transfer">
          <TransferZone onFilesSelected={(files) => setPendingFileName(files[0]?.name ?? null)} />
          {pendingFileName && (
            <TransferProgress fileName={pendingFileName} chunksCompleted={0} totalChunks={1} />
          )}
          <TransferHistory entries={transferHistory} />
        </div>
      )}

      {activePanel === 'cast' && (
        <div className="panel panel--cast">
          <CastSender
            devices={devices}
            stream={null}
            onStart={() => {
              /* wired once a live signaling server and peer connection are available */
            }}
            onStop={() => {}}
          />
        </div>
      )}

      {activePanel === 'settings' && (
        <div className="panel panel--settings">
          <SubtitleSettings settings={subtitleSettings} onChange={handleSubtitleSettingsChange} />
        </div>
      )}
    </Layout>
  )
}

export default App
