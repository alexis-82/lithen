// Verifica che le liste di fork_adblock/liste/ blocchino davvero: richieste verso
// domini presenti solo in d3host (non nelle liste scaricate) e un controllo libero.
// uso: node liste-incluse.mjs PORTA
const base = `http://127.0.0.1:${process.argv[2]}`;
const pausa = (ms) => new Promise((ok) => setTimeout(ok, ms));
const p = await (await fetch(`${base}/json/new?${encodeURIComponent('https://example.org/')}`, { method: 'PUT' })).json();
await pausa(4000);
const ws = new WebSocket(p.webSocketDebuggerUrl);
await new Promise((ok) => { ws.onopen = ok; });
let id = 0; const att = new Map(); const eventi = [];
ws.onmessage = (e) => {
  const m = JSON.parse(e.data);
  if (m.id) att.get(m.id)?.(m); else eventi.push(m);
};
const cmd = (method, params = {}) => new Promise((ok) => { att.set(++id, ok); ws.send(JSON.stringify({ id, method, params })); });
await cmd('Network.enable');
await cmd('Network.setCacheDisabled', { cacheDisabled: true });
const PROVE = [
  'https://ads-api.tiktok.com/',
  'https://data.mistat.xiaomi.com/',
  'https://gemini.yahoo.com/',
  'https://iadsdk.apple.com/',
  'https://example.com/', // controllo: non deve essere bloccato
];
const esiti = {};
for (const u of PROVE) {
  eventi.length = 0;
  await cmd('Runtime.evaluate', {
    expression: `fetch(${JSON.stringify(u)},{mode:'no-cors',cache:'no-store'}).then(()=>1).catch(()=>0)`,
    awaitPromise: true, returnByValue: true,
  });
  await pausa(1500);
  const f = eventi.find((e) => e.method === 'Network.loadingFailed');
  const r = eventi.find((e) => e.method === 'Network.responseReceived');
  esiti[u] = f ? `fallita: ${f.params.errorText} ${f.params.blockedReason ?? ''}`.trim()
    : r ? `risposta ${r.params.response.status} ip=${r.params.response.remoteIPAddress ?? '-'}` : 'nessun evento';
  console.log(`${u.padEnd(36)} ${esiti[u]}`);
}
ws.close();
await fetch(`${base}/json/close/${p.id}`);
