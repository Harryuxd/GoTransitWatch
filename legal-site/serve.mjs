// Local preview of the same handlers deployed by Vercel.
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { resolve, extname, sep } from 'node:path';
import trip from './api/trip.js';
import image from './api/trip-image.js';
import status from './api/trip-status.js';
const root = fileURLToPath(new URL('.', import.meta.url));
const handlers = { '/trip': trip, '/trip/preview.png': image, '/trip/preview-v2.png': image, '/trip/status': status };
const types = { '.html': 'text/html; charset=utf-8', '.css': 'text/css', '.js': 'text/javascript', '.png': 'image/png', '.svg': 'image/svg+xml' };
createServer(async (req, res) => {
  const path = new URL(req.url, 'http://localhost').pathname;
  try {
    if (handlers[path]) return await handlers[path](req, res);
    const relative = path === '/' ? 'index.html' : path.slice(1);
    const name = resolve(root, relative);
    if (!name.startsWith(root + (root.endsWith(sep) ? '' : sep)) || relative.startsWith('.') && relative !== '.well-known/apple-app-site-association' || /^(api|lib|test|node_modules)\//.test(relative)) { res.writeHead(404); return res.end(); }
    const target = path === '/.well-known/apple-app-site-association' || extname(name) ? name : `${name}.html`;
    res.setHeader('Content-Type', types[extname(target)] ?? 'application/json');
    res.end(await readFile(target));
  } catch { res.writeHead(404); res.end('Not found'); }
}).listen(Number(process.env.PORT || 4173), '127.0.0.1', () => console.log('Trip preview: http://127.0.0.1:4173'));
