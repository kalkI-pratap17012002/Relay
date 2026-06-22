import type { ReactNode } from 'react'

interface Props {
  sidebar: ReactNode
  bottomNav: ReactNode
  children: ReactNode
}

// Sidebar is shown on wide viewports and bottomNav on narrow ones; both
// render unconditionally and visibility is controlled entirely by CSS media
// queries, so the same markup serves desktop and mobile without a JS
// viewport check (which would be untestable/unreliable in this environment).
export function Layout({ sidebar, bottomNav, children }: Props) {
  return (
    <div className="layout">
      <aside className="layout__sidebar" aria-label="Devices">
        {sidebar}
      </aside>
      <main className="layout__main">{children}</main>
      <nav className="layout__bottom-nav" aria-label="Primary">
        {bottomNav}
      </nav>
    </div>
  )
}
