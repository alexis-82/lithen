// Stato del motore, blocco di rete e avviso di Google, senza aggiungere liste.
import { writeFileSync } from 'node:fs';
const [port, outDir, nome] = process.argv.slice(2);
const base = `http://127.0.0.1:${port}`;
const pausa = (ms) => new Promise((ok) => setTimeout(ok, ms));

async function apri(url, attesa) {
  const p = await (await fetch(`${base}/json/new?${encodeURIComponent(url)}`, { method: 'PUT' })).json();
  await pausa(attesa);
  const ws = new WebSocket(p.webSocketDebuggerUrl);
  await new Promise((ok, ko) => { ws.onopen = ok; ws.onerror = ko; });
  let id = 0; const att = new Map();
  ws.onmessage = (e) => { const m = JSON.parse(e.data); att.get(m.id)?.(m); };
  const cmd = (method, params = {}) => new Promise((ok) => { att.set(++id, ok); ws.send(JSON.stringify({ id, method, params })); });
  const val = async (expression) => {
    const m = await cmd('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    return m.result?.exceptionDetails ? `ERRORE ${m.result.exceptionDetails.text}` : m.result?.result?.value;
  };
  const chiudi = async () => { ws.close(); await fetch(`${base}/json/close/${p.id}`); };
  return { cmd, val, chiudi };
}

const m = await apri('chrome://adblock-internals', 3000);
console.log('motore:', await m.val(`document.body.innerText.split('\\n').filter(x=>/engine|filters:|Sources/.test(x)).join(' | ')`));
await m.chiudi();

const e = await apri('https://example.org/', 4000);
for (const [n, u] of [
  ['pubblicità Google', 'https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js'],
  ['Google Analytics', 'https://www.google-analytics.com/analytics.js'],
  ['DoubleClick', 'https://securepubads.g.doubleclick.net/tag/js/gpt.js'],
  ['controllo: example.com', 'https://example.com/'],
]) {
  console.log(`${n}: ${await e.val(`fetch(${JSON.stringify(u)},{mode:'no-cors',cache:'no-store'}).then(()=>'caricato').catch(x=>'BLOCCATO')`)}`);
}
await e.chiudi();

const g = await apri('https://www.google.it/', 9000);
console.log('google.it:', await g.val(`(()=>{
  const vis = (e) => e && e.checkVisibility && e.checkVisibility() && e.getBoundingClientRect().height > 50;
  const d = [...document.querySelectorAll('#CXQnmb,[role=dialog],[aria-modal=true]')].filter(vis);
  return JSON.stringify({ href: location.href, dialoghi_visibili: d.length, overflow_body: getComputedStyle(document.body).overflow });
})()`));
const s = await g.cmd('Page.captureScreenshot', { format: 'png' });
if (s.result?.data) writeFileSync(`${outDir}/google-${nome}.png`, Buffer.from(s.result.data, 'base64'));
await g.chiudi();
