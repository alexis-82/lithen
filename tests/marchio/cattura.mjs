// Apre URL in una scheda nuova, la porta in primo piano e ne salva una cattura.
// uso: node cattura.mjs PORTA URL ATTESA_MS FILE.png
import { writeFileSync } from 'node:fs';

const [port, url, ms, out] = process.argv.slice(2);
const page = await (await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(url)}`, { method: 'PUT' })).json();
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((ok, ko) => { ws.onopen = ok; ws.onerror = ko; });
let id = 0;
const wait = {};
ws.onmessage = (e) => { const m = JSON.parse(e.data); if (wait[m.id]) wait[m.id](m); };
const send = (method, params = {}) =>
  new Promise((ok) => { wait[++id] = ok; ws.send(JSON.stringify({ id, method, params })); });
await send('Page.bringToFront');
await new Promise((ok) => setTimeout(ok, Number(ms)));
const shot = await send('Page.captureScreenshot', { format: 'png' });
writeFileSync(out, Buffer.from(shot.result.data, 'base64'));
console.log('salvato', out);
ws.close();
