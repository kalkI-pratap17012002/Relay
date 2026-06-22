interface Props {
  onDismiss: () => void
}

export function Onboarding({ onDismiss }: Props) {
  return (
    <div className="onboarding" role="dialog" aria-label="Welcome to Relay">
      <h1>Welcome to Relay</h1>
      <p>
        Discover nearby devices, transfer files, and cast your screen — all on your local
        network, no cloud required.
      </p>
      <button type="button" onClick={onDismiss}>
        Get Started
      </button>
    </div>
  )
}
