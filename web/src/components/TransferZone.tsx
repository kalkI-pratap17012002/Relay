import { useRef, type DragEvent } from 'react'

interface Props {
  onFilesSelected: (files: File[]) => void
}

export function TransferZone({ onFilesSelected }: Props) {
  const inputRef = useRef<HTMLInputElement>(null)

  function handleDrop(event: DragEvent<HTMLDivElement>) {
    event.preventDefault()
    const files = Array.from(event.dataTransfer.files)
    if (files.length > 0) onFilesSelected(files)
  }

  function handleDragOver(event: DragEvent<HTMLDivElement>) {
    event.preventDefault()
  }

  function handleInputChange(event: React.ChangeEvent<HTMLInputElement>) {
    const files = Array.from(event.target.files ?? [])
    if (files.length > 0) onFilesSelected(files)
  }

  return (
    <div
      data-testid="transfer-drop-zone"
      className="transfer-zone"
      onDrop={handleDrop}
      onDragOver={handleDragOver}
    >
      <p>Drag and drop a file here</p>
      <label>
        Choose file
        <input ref={inputRef} type="file" onChange={handleInputChange} />
      </label>
    </div>
  )
}
