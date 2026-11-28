// Cattura via CDP la prima pagina di un browser con debug remoto.
// uso: node cdp-shot.mjs PORTA FILE.png
import { writeFileSync } from 'node:fs';

const [port, out] = process.argv.slice(2);
const pages = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
const page = pages.find((p) => p.type === 'page');
if (!page) throw new Error('nessuna pagina');
console.log('pagina:', page.title, page.url);

const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((ok, ko) => { ws.onopen = ok; ws.onerror = ko; });
const reply = new Promise((ok) => {
  ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id === 1) ok(m); };
});
ws.send(JSON.stringify({ id: 1, method: 'Page.captureScreenshot', params: { format: 'png' } }));
const m = await reply;
if (!m.result) throw new Error(JSON.stringify(m));
writeFileSync(out, Buffer.from(m.result.data, 'base64'));
console.log('salvato', out);
ws.close();
