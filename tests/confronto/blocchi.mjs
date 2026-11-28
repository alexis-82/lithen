// Apre URL in una scheda nuova e conta le richieste bloccate da Shields.
// uso: node blocchi.mjs PORTA URL ATTESA_MS
// Stampa JSON: {richieste, bloccate, host_bloccati: [...], host_permessi: [...]}.
// host_permessi: host con almeno una richiesta non bloccata.
const [port, url, waitMs] = process.argv.slice(2);
const page = await (await fetch(`http://127.0.0.1:${port}/json/new?about:blank`, { method: 'PUT' })).json();
const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((ok, ko) => { ws.onopen = ok; ws.onerror = ko; });
let id = 0;
const wait = {};
const richieste = new Map();
const bloccate = new Set();
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id && wait[m.id]) wait[m.id](m);
  if (m.method === 'Network.requestWillBeSent') richieste.set(m.params.requestId, m.params.request.url);
  if (m.method === 'Network.loadingFailed' && m.params.errorText === 'net::ERR_BLOCKED_BY_CLIENT') {
    bloccate.add(m.params.requestId);
  }
};
const send = (method, params = {}) =>
  new Promise((ok) => { wait[++id] = ok; ws.send(JSON.stringify({ id, method, params })); });
await send('Network.enable');
await send('Page.navigate', { url });
await new Promise((ok) => setTimeout(ok, Number(waitMs)));
const host = new Set();
const permessi = new Set();
for (const [r, u] of richieste) {
  let h;
  try { h = new URL(u).hostname; } catch { continue; }
  if (!h) continue;
  (bloccate.has(r) ? host : permessi).add(h);
}
console.log(JSON.stringify({
  richieste: richieste.size, bloccate: bloccate.size,
  host_bloccati: [...host].sort(), host_permessi: [...permessi].sort(),
}));
ws.close();
await fetch(`http://127.0.0.1:${port}/json/close/${page.id}`);
