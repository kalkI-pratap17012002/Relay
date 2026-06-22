export interface TransferHistoryEntry {
  transferId: string
  fileName: string
  direction: 'sent' | 'received'
  status: 'complete' | 'failed'
}

interface Props {
  entries: TransferHistoryEntry[]
}

export function TransferHistory({ entries }: Props) {
  if (entries.length === 0) {
    return <p>No transfers yet</p>
  }
  return (
    <ul className="transfer-history">
      {entries.map((entry) => (
        <li key={entry.transferId}>
          <span>{entry.fileName}</span>
          <span>{entry.direction}</span>
          <span>{entry.status}</span>
        </li>
      ))}
    </ul>
  )
}
