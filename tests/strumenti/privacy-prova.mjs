// Prova funzionale: filtro dei parametri e debounce, con clic su un link come farebbe un utente.
const base = `http://127.0.0.1:${process.argv[2]}`;
const pausa = (ms) => new Promise((ok) => setTimeout(ok, ms));
const CASI = [
  ['parametri: dclid via, keep resta', 'https://example.com/?dclid=abc123&keep=1'],
  ['parametri, seconda prova', 'https://www.iana.org/help/example-domains?dclid=abc123&keep=1'],
  ['debounce: salta r.bttn.io', 'https://r.bttn.io/?btn_url=' + encodeURIComponent('https://example.com/?debounce=1')],
];
for (const [nome, link] of CASI) {
  const p = await (await fetch(`${base}/json/new?${encodeURIComponent('https://example.org/')}`, { method: 'PUT' })).json();
  await pausa(6000);
  const ws = new WebSocket(p.webSocketDebuggerUrl);
  await new Promise((ok) => { ws.onopen = ok; });
  let id = 0; const att = new Map(); const reti = [];
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.id) att.get(m.id)?.(m);
    else if (m.method === 'Network.requestWillBeSent' && m.params.type === 'Document') reti.push(m.params.request.url);
  };
  const cmd = (method, params = {}) => new Promise((ok) => { att.set(++id, ok); ws.send(JSON.stringify({ id, method, params })); });
  await cmd('Network.enable');
  await cmd('Runtime.evaluate', { expression: `(()=>{const a=document.createElement('a');a.href=${JSON.stringify(link)};document.body.append(a);a.click()})()` });
  await pausa(6000);
  const r = await cmd('Runtime.evaluate', { expression: 'location.href', returnByValue: true });
  console.log(`${nome}\n  link:   ${link}\n  arrivo: ${r.result?.result?.value}\n  richieste documento: ${JSON.stringify(reti)}`);
  ws.close();
  await fetch(`${base}/json/close/${p.id}`);
}
