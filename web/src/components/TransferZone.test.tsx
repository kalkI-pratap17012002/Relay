import { describe, it, expect, vi } from 'vitest'
import { render, screen, fireEvent } from '@testing-library/react'
import { TransferZone } from './TransferZone'

function makeFile(name: string): File {
  return new File(['content'], name, { type: 'text/plain' })
}

describe('TransferZone', () => {
  it('calls onFilesSelected when a file is dropped onto the zone', () => {
    const onFilesSelected = vi.fn()
    render(<TransferZone onFilesSelected={onFilesSelected} />)
    const file = makeFile('photo.png')
    const zone = screen.getByTestId('transfer-drop-zone')

    fireEvent.drop(zone, { dataTransfer: { files: [file] } })

    expect(onFilesSelected).toHaveBeenCalledWith([file])
  })

  it('calls onFilesSelected when a file is chosen via the file picker', () => {
    const onFilesSelected = vi.fn()
    render(<TransferZone onFilesSelected={onFilesSelected} />)
    const file = makeFile('doc.pdf')
    const input = screen.getByLabelText(/choose file/i) as HTMLInputElement

    fireEvent.change(input, { target: { files: [file] } })

    expect(onFilesSelected).toHaveBeenCalledWith([file])
  })
})
