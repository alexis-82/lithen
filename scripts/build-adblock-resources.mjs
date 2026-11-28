// Costruisce la libreria degli script di Shields come fa brave-core-crx-packager.
// Uso: node build-adblock-resources.mjs CARTELLA_UBLOCK RISORSE_BRAVE.json USCITA.json
import { readFile, writeFile } from 'node:fs/promises'
import path from 'node:path'
import { pathToFileURL } from 'node:url'

const [ublockDir, braveResourcesFile, outFile] = process.argv.slice(2)

const MIME_BY_EXTENSION = {
  // La risorsa `empty` è un file vuoto senza estensione.
  '': 'text/plain',
  '.css': 'text/css',
  '.gif': 'image/gif',
  '.html': 'text/html',
  '.js': 'application/javascript',
  '.json': 'application/json',
  '.mp3': 'audio/mp3',
  '.mp4': 'video/mp4',
  '.png': 'image/png',
  '.txt': 'text/plain',
  '.xml': 'text/xml',
}

const importFrom = (relative) =>
  import(pathToFileURL(path.resolve(ublockDir, relative)).href)

async function redirectResources() {
  const { default: redirects } = await importFrom('src/js/redirect-resources.js')
  const out = []
  for (const [name, details] of redirects) {
    // google-ima-dai.js è escluso anche dal packager di Brave.
    if (name === 'google-ima-dai.js') continue
    const mime = MIME_BY_EXTENSION[path.extname(name)]
    if (!mime) throw new Error(`Tipo sconosciuto per ${name}`)
    const data = await readFile(path.resolve(ublockDir, 'src/web_accessible_resources', name))
    const aliases = details.alias === undefined ? [] : [details.alias].flat()
    out.push({ name, aliases, kind: { mime }, content: data.toString('base64') })
  }
  return out
}

async function scriptlets() {
  const { builtinScriptlets } = await importFrom('src/js/resources/scriptlets.js')
  const names = new Set(builtinScriptlets.map((s) => s.name))
  for (const s of builtinScriptlets) {
    for (const dependency of s.dependencies ?? []) {
      if (!names.has(dependency)) throw new Error(`${s.name}: manca ${dependency}`)
    }
  }
  return builtinScriptlets.map((s) => ({
    name: s.name,
    aliases: s.aliases ?? [],
    kind: { mime: 'application/javascript' },
    content: Buffer.from(s.fn.toString()).toString('base64'),
    dependencies: s.dependencies ?? [],
  }))
}

const brave = JSON.parse(await readFile(braveResourcesFile, 'utf8'))
const redirects = await redirectResources()
const builtins = await scriptlets()
await writeFile(outFile, JSON.stringify([...redirects, ...brave, ...builtins]))
console.log(`risorse: ${redirects.length} reindirizzamenti, ${brave.length} di Brave, ${builtins.length} script`)
