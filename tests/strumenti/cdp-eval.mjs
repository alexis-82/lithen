// Apre URL in una nuova scheda, attende, valuta JS e stampa il risultato.
// uso: node cdp-eval.mjs PORTA URL ATTESA_MS 'ESPRESSIONE'
const [port, url, waitMs, expr] = process.argv.slice(2);
const res = await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(url)}`, { method: 'PUT' });
const page = await res.json();
await new Promise((ok) => setTimeout(ok, Number(waitMs)));

const ws = new WebSocket(page.webSocketDebuggerUrl);
await new Promise((ok, ko) => { ws.onopen = ok; ws.onerror = ko; });
const reply = new Promise((ok) => {
  ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id === 1) ok(m); };
});
ws.send(JSON.stringify({
  id: 1,
  method: 'Runtime.evaluate',
  params: { expression: expr, awaitPromise: true, returnByValue: true },
}));
const m = await reply;
const r = m.result ?? {};
if (r.exceptionDetails) console.log('ERRORE', JSON.stringify(r.exceptionDetails).slice(0, 600));
else console.log(typeof r.result?.value === 'string' ? r.result.value : JSON.stringify(r.result?.value));
ws.close();
await fetch(`http://127.0.0.1:${port}/json/close/${page.id}`);
