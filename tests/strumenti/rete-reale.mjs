// Mostra cosa succede davvero alle richieste verso gli host pubblicitari.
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
  'https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js',
  'https://www.google-analytics.com/analytics.js',
  'https://securepubads.g.doubleclick.net/tag/js/gpt.js',
  'https://example.com/',
];
for (const u of PROVE) {
  eventi.length = 0;
  const r = await cmd('Runtime.evaluate', {
    expression: `fetch(${JSON.stringify(u)},{mode:'no-cors',cache:'no-store'}).then(r=>r.type+' '+r.status).catch(()=>'ERRORE')`,
    awaitPromise: true, returnByValue: true,
  });
  await pausa(1500);
  console.log(`\n${u}\n  fetch: ${r.result?.result?.value}`);
  for (const e of eventi) {
    const q = e.params;
    if (e.method === 'Network.requestWillBeSent') {
      console.log(`  richiesta: ${q.request.url.slice(0, 80)}${q.redirectResponse ? ` (redirect da ${q.redirectResponse.status})` : ''}`);
    } else if (e.method === 'Network.responseReceived') {
      console.log(`  risposta: ${q.response.status} ${q.response.url.slice(0, 70)} ip=${q.response.remoteIPAddress ?? '-'} byte=${q.response.encodedDataLength}`);
    } else if (e.method === 'Network.loadingFailed') {
      console.log(`  fallita: ${q.errorText} ${q.blockedReason ?? ''}`);
    }
  }
}
ws.close();
await fetch(`${base}/json/close/${p.id}`);
