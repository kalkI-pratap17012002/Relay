import https from 'node:https'
import fs from 'node:fs'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const root = path.join(__dirname, '..', 'dist')
const certDir = path.join(__dirname, '..', '.local-cert')
const PORT = process.env.PORT ? Number(process.env.PORT) : 8443

const MIME_TYPES = {
  '.html': 'text/html',
  '.js': 'text/javascript',
  '.css': 'text/css',
  '.json': 'application/json',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
}

export const CONTENT_SECURITY_POLICY = [
  "default-src 'self'",
  "script-src 'self'",
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data:",
  "connect-src 'self' ws: wss:",
  "media-src 'self' blob:",
  "frame-ancestors 'none'",
].join('; ')

const SECURITY_HEADERS = {
  'Content-Security-Policy': CONTENT_SECURITY_POLICY,
  'X-Content-Type-Options': 'nosniff',
  'Referrer-Policy': 'no-referrer',
  'Permissions-Policy': 'camera=(), microphone=(), display-capture=(self)',
}

function serveFile(res, filePath, extraHeaders = {}) {
  fs.readFile(filePath, (err, data) => {
    if (err) {
      res.writeHead(404, SECURITY_HEADERS)
      res.end('Not found')
      return
    }
    const ext = path.extname(filePath)
    res.writeHead(200, {
      'Content-Type': MIME_TYPES[ext] ?? 'application/octet-stream',
      ...SECURITY_HEADERS,
      ...extraHeaders,
    })
    res.end(data)
  })
}

export function createServer() {
  return https.createServer(
    {
      key: fs.readFileSync(path.join(certDir, 'key.pem')),
      cert: fs.readFileSync(path.join(certDir, 'cert.pem')),
    },
    (req, res) => {
      const urlPath = (req.url ?? '/').split('?')[0]
      const requested = urlPath === '/' ? '/index.html' : urlPath
      const filePath = path.join(root, decodeURIComponent(requested))

      if (!filePath.startsWith(root)) {
        res.writeHead(403, SECURITY_HEADERS)
        res.end('Forbidden')
        return
      }

      fs.access(filePath, fs.constants.R_OK, (err) => {
        if (err) {
          // SPA fallback for client-side routes.
          serveFile(res, path.join(root, 'index.html'))
          return
        }
        serveFile(res, filePath)
      })
    }
  )
}

if (import.meta.url === `file://${process.argv[1]}`) {
  createServer().listen(PORT, () => {
    console.log(`Relay web app running at https://localhost:${PORT}`)
  })
}
