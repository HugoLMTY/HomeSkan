// Writes the place-file fixtures: <fixtures dir>/place/<case>.input.json (the library scans HomeSkan exports) and
// <case>.expected.json (the file HomeSku itself would write for them: placeNext, scanProps, scanForFile, placeFileOf).
// Run rooms.ts first, then from this folder with HomeSku's sources at $HOMESKU_SRC:
//   node --experimental-strip-types --no-warnings --import ./reg.mjs place.ts <fixtures dir>
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { analyzeRoom } from 'src/lib/room/analyze'
import { placeAt } from 'src/lib/room/demo'
import type { RoomData, RoomScan, SceneKind } from 'src/lib/room/types'
import { placeNext } from 'src/lib/place/layout'
import { parsePlaceFile, placeFileOf } from 'src/lib/place/place-file'
import { scanProps } from 'src/lib/place/scan-props'
import type { PlaceScan } from 'src/lib/place/types'

const root = process.argv[2] ?? '.'
const out = path.join(root, 'place')
mkdirSync(out, { recursive: true })

const EXPORTED_AT = '2026-03-01T12:00:00.000Z'
const load = (name: string): { kind: SceneKind; room: RoomData } => JSON.parse(readFileSync(path.join(root, 'rooms', `${name}.json`), 'utf8'))

/** What the library of the phone holds for a scan (plus fields HomeSku never sees, kept in `extra`). */
interface LibraryScan extends RoomScan {
  groupId?: string
}

const entry = (id: string, name: string, capturedAt: string, fixture: { kind: SceneKind; room: RoomData }, extra: Partial<LibraryScan> = {}): LibraryScan => ({
  id,
  name,
  capturedAt,
  source: 'roomplan',
  kind: fixture.kind,
  room: fixture.room,
  ...extra,
})

/** The place HomeSku builds when these scans arrive one after the other (`applyReport`, new scan), as `PlaceData`. */
function placeOf(name: string, scans: LibraryScan[]) {
  const placed: PlaceScan[] = []
  for (const s of scans) {
    const { groupId: _groupId, ...scan } = s
    const placement = placeNext(
      placed.map((p) => ({ placement: p.placement, bounds: analyzeRoom(p.room, p.kind).bounds })),
      analyzeRoom(scan.room, scan.kind).bounds,
    )
    placed.push({ ...scan, placement, ...scanProps(scan.room, [], {}), updatedAt: EXPORTED_AT })
  }
  const createdAt = scans.map((s) => s.capturedAt).sort()[0] ?? EXPORTED_AT
  return { id: 'x', name, createdAt, updatedAt: EXPORTED_AT, floors: [], scans: placed }
}

const stairsRoom = (): RoomData => {
  const room = structuredClone(load('demo-living-room').room)
  room.objects.push({ id: 'stairs-obj-1', category: 'stairs', dimensions: [0.9, 2.6, 3.2], transform: placeAt(1.234, 1.3, -2.5, 0.7) })
  room.objects.push({ id: 'stairs-obj-2', category: 'stairs', dimensions: [2.4, 2.6, 0.95], transform: placeAt(-3.1, 1.3, 0.4, 2.2) })
  return room
}

const demo = ['demo-living-room', 'demo-studio', 'demo-hall', 'demo-terrace']
const cases: Record<string, { name: string; scans: LibraryScan[] }> = {
  'demo-rooms': {
    name: 'Appartement du Théâtre',
    scans: demo.map((n, i) =>
      entry(`scan-${i + 1}`, n, `2026-02-0${i + 1}T10:00:00.000Z`, load(n), i === 1
        ? {
            draft: { id: 'draft-1', segments: 2, resumable: true },
            mapId: 'map-1',
            delivery: 'sent',
            groupId: 'group-1',
            geo: { lat: 48.8566, lon: 2.3522, accuracy: 12.5, bearing: 90.5, bearingAccuracy: 5 },
          }
        : {}),
    ),
  },
  tags: { name: 'Tags', scans: [entry('scan-a', 'Salon tagué', '2026-02-10T09:00:00.000Z', load('case-tags')), entry('scan-b', 'Studio', '2026-02-09T09:00:00.000Z', load('demo-studio'))] },
  stairs: { name: 'Stairs', scans: [entry('scan-s', 'Hall with stairs', '2026-02-11T09:00:00.000Z', { kind: 'indoor', room: stairsRoom() }), entry('scan-t', 'Hall', '2026-02-12T09:00:00.000Z', load('demo-hall'))] },
  single: {
    name: '',
    scans: [entry('scan-1', 'Only room', '2026-02-13T09:00:00.000Z', load('demo-living-room'), { previous: load('demo-studio').room })],
  },
}

for (const [name, c] of Object.entries(cases)) {
  const file = placeFileOf([placeOf(c.name, c.scans)], EXPORTED_AT)
  const parsed = parsePlaceFile(JSON.parse(JSON.stringify(file)))
  if (!parsed.ok) throw new Error(`${name}: HomeSku refuses its own file (${parsed.reason})`)
  console.log(`${name}: parsePlaceFile ok, skipped places=${parsed.skipped.places} rooms=${parsed.skipped.rooms}, scans=${parsed.file.places[0]!.scans.length}`)
  if (parsed.skipped.places || parsed.skipped.rooms) throw new Error(`${name}: something was skipped`)
  writeFileSync(path.join(out, `${name}.input.json`), JSON.stringify({ name: c.name, scans: c.scans }, null, 1) + '\n')
  writeFileSync(path.join(out, `${name}.expected.json`), JSON.stringify(file, null, 1) + '\n')
}
