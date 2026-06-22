import { describe, it, expect } from 'vitest'
import { render, screen } from '@testing-library/react'
import { Layout } from './Layout'

describe('Layout', () => {
  it('renders sidebar, main content, and bottom nav as proper landmarks', () => {
    render(
      <Layout sidebar={<p>Device list</p>} bottomNav={<p>Nav items</p>}>
        <p>Main content</p>
      </Layout>
    )

    expect(screen.getByRole('complementary')).toHaveTextContent('Device list')
    expect(screen.getByRole('main')).toHaveTextContent('Main content')
    expect(screen.getByRole('navigation')).toHaveTextContent('Nav items')
  })
})
