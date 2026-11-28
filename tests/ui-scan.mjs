// Cerca residui dei componenti rimossi nelle pagine interne del browser.
// Uso: node tests/ui-scan.mjs PORTA   (browser avviato con --remote-debugging-port)
const port = process.argv[2] ?? '9350';
const base = `http://127.0.0.1:${port}`;

const KEYWORDS = /rewards?|premi\b|\bbat\b|wallet|portafogli|web3|cripto|crypto|\bleo\b|ai chat|chat ia|intelligenza artificiale|\bvpn\b|brave news|notizie|\bnews\b|talk|playlist|\btor\b|onion|p3a|telemetri|diagnostic|statistiche|sondagg|ping|web discovery|background|in background|wayback|speedreader|acquist|purchase|sottoscri|abbonament|licenz|gemini|glic|assistente|\bia\b|\bai\b/i;

const INTERNAL_PAGES = [
  'rewards', 'rewards-internals', 'wallet', 'ledger', 'trezor', 'wallet-panel.top-chrome',
  'leo-ai', 'ai-chat', 'chat', 'ai-chat-agent-profile', 'vpn', 'vpn-panel', 'brave-vpn',
  'news', 'news-internals', 'brave-news-internals', 'talk', 'playlist', 'playlist-panel',
  'tor-internals', 'onion', 'skus-internals', 'email-aliases', 'brave-origin-startup',
  'adblock', 'adblock-internals', 'speedreader', 'welcome', 'welcome-new', 'newtab',
  'glic', 'glic-experimental-opt-in', 'skills', 'contextual-tasks', 'notebooks-internals',
  'private-ai-internals', 'on-device-internals', 'whats-new', 'updater', 'feedback',
];

const SETTINGS_ROUTES = [
  '', 'getStarted', 'appearance', 'braveContent', 'newTab', 'shields', 'rewards', 'socialBlocking',
  'privacy', 'web3', 'wallet', 'leo', 'leoAssistant', 'braveNews', 'braveTalk', 'playlist', 'tor',
  'vpn', 'braveVPN', 'search', 'extensions', 'braveSync', 'braveOrigin', 'system', 'help',
  'autofill', 'languages', 'downloads', 'accessibility',
];

const VISIBLE_TEXT = `(() => {
  const out = [];
  const walk = (root) => root.querySelectorAll('*').forEach((el) => {
    if (el.shadowRoot) walk(el.shadowRoot);
    const own = [...el.childNodes].filter((n) => n.nodeType === 3)
      .map((n) => n.textContent.trim()).filter(Boolean).join(' ');
    if (own && el.checkVisibility && el.checkVisibility()) out.push(own);
  });
  walk(document);
  return JSON.stringify({ href: location.href, title: document.title, lines: out });
})()`;

// Le pagine si caricano a pezzi: legge finché il testo resta uguale per due controlli.
async function inspect(url, minWaitMs) {
  const page = await (await fetch(`${base}/json/new?${encodeURIComponent(url)}`, { method: 'PUT' })).json();
  await new Promise((ok) => setTimeout(ok, minWaitMs));
  const ws = new WebSocket(page.webSocketDebuggerUrl);
  await new Promise((ok, ko) => { ws.onopen = ok; ws.onerror = ko; });
  let id = 0;
  const pending = new Map();
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    pending.get(m.id)?.(m);
  };
  const read = () => new Promise((ok) => {
    pending.set(++id, ok);
    ws.send(JSON.stringify({ id, method: 'Runtime.evaluate', params: { expression: VISIBLE_TEXT, returnByValue: true } }));
  });
  let last = '';
  let value = '{"href":"?","title":"?","lines":[]}';
  let stable = false;
  for (let i = 0; i < 12; i++) {
    value = (await read()).result?.result?.value ?? value;
    const count = JSON.parse(value).lines.length;
    if (value === last && (count > 1 || i >= 7)) { stable = true; break; }
    last = value;
    await new Promise((ok) => setTimeout(ok, 1500));
  }
  ws.close();
  await fetch(`${base}/json/close/${page.id}`);
  return { ...JSON.parse(value), stable };
}

const hits = (lines) => [...new Set(lines.filter((l) => KEYWORDS.test(l)))].map((l) => l.slice(0, 150));

console.log('# Elenco delle pagine interne');
const urls = await inspect('chrome://chrome-urls', 4000);
const registered = urls.lines.filter((l) => /^(chrome|brave):\/\//.test(l));
console.log(`totale: ${registered.length}`);
console.log(registered.filter((l) => KEYWORDS.test(l)).join('\n') || '(nessuna con parole chiave)');

console.log('\n# Pagine dei componenti rimossi');
for (const name of INTERNAL_PAGES) {
  const r = await inspect(`chrome://${name}/`, 2500);
  const reached = !r.href.startsWith('chrome-error:') && r.lines.length > 0;
  console.log(`${reached ? 'APERTA ' : 'assente'} chrome://${name}/ -> ${r.href} | ${r.title} | righe ${r.lines.length}`);
  if (reached) hits(r.lines).slice(0, 8).forEach((h) => console.log(`    ${h}`));
}

console.log('\n# Impostazioni');
for (const route of SETTINGS_ROUTES) {
  const r = await inspect(`chrome://settings/${route}`, 3500);
  const found = hits(r.lines);
  console.log(`-- /${route} -> ${r.href}: ${r.lines.length} righe lette, ${found.length} sospette${r.stable ? '' : ' (CARICAMENTO NON STABILE)'}`);
  found.slice(0, 25).forEach((h) => console.log(`    ${h}`));
}

console.log('\n# Nuova scheda');
const ntp = await inspect('chrome://newtab/', 4000);
ntp.lines.slice(0, 40).forEach((l) => console.log(`    ${l.slice(0, 150)}`));
