interface Props {
  deviceName: string
  confirmationCode: string
  onAccept: () => void
  onReject: () => void
}

export function PairingModal({ deviceName, confirmationCode, onAccept, onReject }: Props) {
  return (
    <div role="dialog" aria-modal="true" className="pairing-modal">
      <p>Pair with {deviceName}?</p>
      <p className="pairing-modal__code">{confirmationCode}</p>
      <p>Confirm this code matches on both devices.</p>
      <button type="button" onClick={onAccept}>
        Accept
      </button>
      <button type="button" onClick={onReject}>
        Reject
      </button>
    </div>
  )
}
