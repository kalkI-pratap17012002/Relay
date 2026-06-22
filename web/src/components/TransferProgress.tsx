interface Props {
  fileName: string
  chunksCompleted: number
  totalChunks: number
}

export function TransferProgress({ fileName, chunksCompleted, totalChunks }: Props) {
  const percent = totalChunks === 0 ? 0 : Math.round((chunksCompleted / totalChunks) * 100)
  return (
    <div className="transfer-progress">
      <span className="transfer-progress__name">{fileName}</span>
      <div
        role="progressbar"
        aria-valuenow={percent}
        aria-valuemin={0}
        aria-valuemax={100}
        className="transfer-progress__bar"
      >
        <div className="transfer-progress__fill" style={{ width: `${percent}%` }} />
      </div>
      <span className="transfer-progress__percent">{percent}%</span>
    </div>
  )
}
