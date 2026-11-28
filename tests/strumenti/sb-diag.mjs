// Stato reale di Safe Browsing e richieste registrate da chrome://safe-browsing.
const base = `http://127.0.0.1:${process.argv[2]}`;
const pausa = (ms) => new Promise((ok) => setTimeout(ok, ms));
async function apri(url) {
  const p = await (await fetch(`${base}/json/new?${encodeURIComponent(url)}`, { method: 'PUT' })).json();
  await pausa(1500);
  const ws = new WebSocket(p.webSocketDebuggerUrl);
  await new Promise((ok) => { ws.onopen = ok; });
  let id = 0; const att = new Map();
  ws.onmessage = (e) => { const m = JSON.parse(e.data); att.get(m.id)?.(m); };
  const val = (expression) => new Promise((ok) => {
    att.set(++id, (m) => ok(m.result?.result?.value));
    ws.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression, returnByValue: true } }));
  });
  return { val, chiudi: async () => { ws.close(); await fetch(`${base}/json/close/${p.id}`); } };
}
const sb = await apri('chrome://safe-browsing');
await pausa(Number(process.argv[3] ?? 60000));
const testo = await sb.val('document.body.innerText');
const righe = String(testo).split('\n');
const i = righe.findIndex((l) => /Download Protection|CSBRR|Client Download/i.test(l));
console.log('sezioni:', righe.filter((l) => /^[A-Z][A-Za-z ]{3,40}$/.test(l)).slice(0, 25).join(' | '));
for (const parola of ['ClientDownloadRequest', 'client_download', 'download_type', '"url"', 'threatListUpdates']) {
  const n = righe.filter((l) => l.includes(parola)).length;
  console.log(`${parola}: ${n} righe`);
}
const dl = righe.filter((l) => /"url"|"file_basename"|"download_type"|"referrer"/.test(l)).slice(0, 12);
console.log(dl.join('\n').slice(0, 1200));
await sb.chiudi();
const pr = await apri('chrome://prefs-internals');
await pausa(2500);
const raw = await pr.val('document.body.innerText');
try {
  const j = JSON.parse(raw);
  console.log('safebrowsing:', JSON.stringify(j.safebrowsing ?? null).slice(0, 300));
  console.log('sb enabled nel profilo:', JSON.stringify(j.safebrowsing?.enabled));
} catch { console.log('prefs non JSON:', String(raw).slice(0, 200)); }
await pr.chiudi();
