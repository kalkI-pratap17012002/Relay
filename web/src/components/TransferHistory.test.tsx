import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { TransferHistory } from './TransferHistory'

describe('TransferHistory', () => {
  it('lists past transfers with direction and status', () => {
    render(
      <TransferHistory
        entries={[
          { transferId: 't1', fileName: 'a.txt', direction: 'sent', status: 'complete' },
          { transferId: 't2', fileName: 'b.txt', direction: 'received', status: 'failed' },
        ]}
      />
    )
    expect(screen.getByText('a.txt')).toBeInTheDocument()
    expect(screen.getByText('b.txt')).toBeInTheDocument()
    expect(screen.getByText(/sent/i)).toBeInTheDocument()
    expect(screen.getByText(/received/i)).toBeInTheDocument()
    expect(screen.getByText(/failed/i)).toBeInTheDocument()
  })

  it('shows an empty state with no history', () => {
    render(<TransferHistory entries={[]} />)
    expect(screen.getByText(/no transfers yet/i)).toBeInTheDocument()
  })
})
