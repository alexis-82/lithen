// Elenca i componenti registrati e il loro stato.
const base = `http://127.0.0.1:${process.argv[2]}`;
const pausa = (ms) => new Promise((ok) => setTimeout(ok, ms));
const p = await (await fetch(`${base}/json/new?${encodeURIComponent('chrome://components')}`, { method: 'PUT' })).json();
await pausa(5000);
const ws = new WebSocket(p.webSocketDebuggerUrl);
await new Promise((ok) => { ws.onopen = ok; });
let id = 0; const att = new Map();
ws.onmessage = (e) => { const m = JSON.parse(e.data); att.get(m.id)?.(m); };
const val = (expression) => new Promise((ok) => {
  att.set(++id, (m) => ok(m.result?.result?.value));
  ws.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression, returnByValue: true, awaitPromise: true } }));
});
console.log(await val(`(()=>{const out=[];const walk=(r)=>{r.querySelectorAll('*').forEach(e=>{if(e.shadowRoot)walk(e.shadowRoot)});r.querySelectorAll('.component-name,[id^="component-"],.component').forEach(c=>out.push(c.innerText.replace(/\\s+/g,' ').trim()))};walk(document);return [...new Set(out)].join('\\n')||document.body.innerText})()`));
ws.close();
await fetch(`${base}/json/close/${p.id}`);
