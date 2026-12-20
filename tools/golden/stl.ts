// Writes the STL golden fixtures: for each demo room, the analysis HomeSku's analyzer gives (the input of the Swift
// export) and the files HomeSku's roomStlFiles writes (what the Swift export must reproduce byte for byte); a ZIP
// made by HomeSku's zipStore; and the exportName cases.
// Run from this folder with HomeSku's sources at $HOMESKU_SRC:
//   node --experimental-strip-types --no-warnings --import ./reg.mjs stl.ts <fixtures dir>
// <fixtures dir> holds `rooms/demo-*.json` (see rooms.ts); the output goes to <fixtures dir>/stl.
import { mkdirSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { analyzeRoom } from 'src/lib/room/analyze'
import { exportName, roomStlFiles } from 'src/lib/room/stl'
import { zipStore } from 'src/lib/room/zip'

const fixtures = process.argv[2] ?? '.'
const out = path.join(fixtures, 'stl')
rmSync(out, { recursive: true, force: true })
mkdirSync(out, { recursive: true })

for (const file of readdirSync(path.join(fixtures, 'rooms')).filter((f) => /^demo-.*\.json$/.test(f)).sort()) {
  const name = file.replace(/\.json$/, '')
  const { kind, room } = JSON.parse(readFileSync(path.join(fixtures, 'rooms', file), 'utf8'))
  const analysis = analyzeRoom(room, kind)
  const dir = path.join(out, name)
  mkdirSync(dir, { recursive: true })
  writeFileSync(path.join(dir, 'analysis.json'), JSON.stringify(analysis) + '\n')
  const files = roomStlFiles(analysis)
  for (const f of files) {
    const target = path.join(dir, 'files', f.path)
    mkdirSync(path.dirname(target), { recursive: true })
    writeFileSync(target, f.data)
  }
  // The order of the files matters too: the test compares the list.
  writeFileSync(path.join(dir, 'order.json'), JSON.stringify(files.map((f) => f.path), null, 1) + '\n')
  console.log(`${name}: ${files.length} files, ${files.reduce((s, f) => s + f.data.length, 0)} bytes`)
}

// A small archive with a fixed local date (the DOS date has no time zone): text, an empty file, UTF-8 names, all byte values.
const enc = new TextEncoder()
const entries = [
  { path: 'room.stl', data: enc.encode('solid room\nendsolid room\n') },
  { path: 'furniture/table-1.stl', data: enc.encode('solid table-1\nendsolid table-1\n') },
  { path: 'é/vide.txt', data: new Uint8Array() },
  { path: 'bytes.bin', data: Uint8Array.from({ length: 256 }, (_, i) => i) },
  { path: 'manifest.csv', data: enc.encode('file,group\nroom.stl,all\n') },
]
writeFileSync(path.join(out, 'zip-sample.zip'), zipStore(entries, new Date(2025, 0, 2, 3, 4, 6)))
writeFileSync(
  path.join(out, 'zip-sample.json'),
  JSON.stringify({ date: [2025, 1, 2, 3, 4, 6], entries: entries.map((e) => ({ path: e.path, base64: Buffer.from(e.data).toString('base64') })) }, null, 1) + '\n',
)

const names = [
  'Living room', 'Salon d’été', "Salon d'été", 'Pièce 2', 'Cuisine & salle à manger', 'Chambre n°1', 'Œuvre à l’Île', 'ÉCOLE',
  '  spaced   out  ', 'washerDryer', 'RoomWithCamelCase', 'Garage 🚗', '🏠', '???', '', 'Ça va très bien', 'naïve café', '日本語の部屋', 'a--b__c', '-Edge-', 'Zoë 3', 'Straße', 'İstanbul',
]
writeFileSync(path.join(out, 'export-names.json'), JSON.stringify(names.map((input) => ({ input, output: exportName(input) })), null, 1) + '\n')
console.log('zip and names written')
