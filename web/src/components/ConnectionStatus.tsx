import type { ConnectionState } from '../cast/webrtc-client'
import type { ConnectionStats } from '../cast/connection-monitor'

interface Props {
  connectionState: ConnectionState
  stats?: ConnectionStats | null
}

const LABELS: Record<ConnectionState, string> = {
  new: 'Connecting',
  connecting: 'Connecting',
  connected: 'Connected',
  disconnected: 'Reconnecting',
  failed: 'Failed',
  closed: 'Closed',
}

export function ConnectionStatus({ connectionState, stats }: Props) {
  return (
    <div className="connection-status" data-state={connectionState}>
      <span>{LABELS[connectionState]}</span>
      {stats && (
        <span className="connection-status__stats">
          {Math.round(stats.bitrateKbps)} kbps · {Math.round(stats.roundTripTimeMs)} ms RTT ·{' '}
          {stats.packetsLost} lost
        </span>
      )}
    </div>
  )
}
