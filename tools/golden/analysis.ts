// Writes the extra room fixtures of the analysis tests (the scenarios of HomeSku's analyze.test.ts) and, for EVERY
// room fixture in <fixtures dir>/rooms, the expected analysis in <fixtures dir>/analysis.
// Run rooms.ts first (it writes the demo rooms), then from this folder with HomeSku's sources at $HOMESKU_SRC:
//   node --experimental-strip-types --no-warnings --import ./reg.mjs analysis.ts <fixtures dir>
import { mkdirSync, readdirSync, readFileSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { analyzeRoom } from 'src/lib/room/analyze'
import { buildDemoRoom, buildRoom, DEMO_ROOMS, type RoomSpec } from 'src/lib/room/demo'
import type { RoomData, SceneKind } from 'src/lib/room/types'

const root = process.argv[2] ?? '.'
const roomsDir = path.join(root, 'rooms')
const analysisDir = path.join(root, 'analysis')
mkdirSync(roomsDir, { recursive: true })
mkdirSync(analysisDir, { recursive: true })

const living = DEMO_ROOMS[0]!.spec
const studio = DEMO_ROOMS[1]!.spec
const terrace = DEMO_ROOMS.find((d) => d.kind === 'outdoor')!
const terraceRoom = buildDemoRoom(terrace.id)

/** A corridor like a real scan's: a T of three branches, the end of one without a wall (it opens on another room). */
const corridor = (rotation: number, openEdges: number[], end: [number, number] = [0, 3.4]): RoomSpec => ({
  corners: [[-2.4, 0], [2.4, 0], [2.4, 1.2], [1, 1.2], [1, 3.4], end, [0, 1.2], [-1.2, 1.2], [-1.2, 2.2], [-2.4, 2.2]],
  height: 2.4,
  doors: [],
  windows: [],
  objects: [],
  rotation,
  openEdges,
})

const cases: Record<string, { kind: SceneKind; room: RoomData }> = {}
const add = (name: string, room: RoomData, kind: SceneKind = 'indoor') => {
  cases[name] = { kind, room }
}

// The living room turned several ways (the demo one is at 28°), and at the world origin.
add('living-rot-0', buildRoom({ ...living, rotation: 0, origin: [0, 0] }))
for (const [name, rotation] of [['90', 90], ['137', 137], ['211', 211], ['neg75', -75]] as const) {
  add(`living-rot-${name}`, buildRoom({ ...living, rotation }))
}

add('square', buildRoom({ corners: [[0, 0], [4, 0], [4, 4], [0, 4]], height: 2.4, doors: [], windows: [], objects: [] }))

// A wall split in two halves.
{
  const room = buildRoom({ ...living, rotation: 0, origin: [0, 0], wallGap: 0 })
  const wall = room.walls[0]!
  const half = wall.dimensions[0] / 2
  const [first, second] = [-1, 1].map((k) => ({
    ...wall,
    id: `split-${k}`,
    dimensions: [half, wall.dimensions[1], wall.dimensions[2]],
    transform: wall.transform.map((v, i) => (i === 12 ? v + (k * half) / 2 : v)),
  }))
  room.walls = [first!, second!, ...room.walls.slice(1)]
  add('split-wall', room)
}

// A room missing one wall.
{
  const room = buildRoom({ ...living, rotation: 0, origin: [0, 0] })
  room.walls = room.walls.filter((_, i) => i !== 1)
  add('missing-wall', room)
}

for (const [name, rotation] of [['0', 0], ['42', 42], ['107', 107], ['neg30', -30]] as const) {
  add(`corridor-open-${name}`, buildRoom(corridor(rotation, [4])))
}
add('corridor-squared', buildRoom(corridor(42, [4], [0, 3.9])))
add('corridor-open-twice', buildRoom(corridor(42, [4, 7])))

add('no-walls', { walls: [], doors: [], windows: [], openings: [], objects: [] })
add('indoor-no-walls-objects', { ...terraceRoom, walls: [] })
add('outdoor-no-walls-no-objects', { ...terraceRoom, walls: [], objects: [] }, 'outdoor')
add('terrace-as-indoor', terraceRoom, 'indoor')
add('outdoor-no-walls', { ...terraceRoom, walls: [], doors: [], windows: [] }, 'outdoor')

// Hand-made tags, and a floor that is not at the usual height.
add('tags', buildRoom({
  ...living,
  rotation: 63,
  tags: [
    { type: 'plant', at: [0.5, 0.5], look: [0, -1] },
    { type: 'rug', at: [1.5, 2.8], end: [3.5, 2.8], look: [0, -1], height: 0.1 },
    { type: 'floor-lamp', at: [4.8, 3.4], look: [-1, 0] },
  ],
}))
add('floor-y', buildRoom({ ...studio, floorY: 0.35, rotation: 75, origin: [-4, 2] }))

for (const [name, file] of Object.entries(cases)) {
  writeFileSync(path.join(roomsDir, `case-${name}.json`), JSON.stringify(file, null, 1) + '\n')
}

// The expected analysis of every room fixture, the demo ones included.
let count = 0
for (const f of readdirSync(roomsDir).filter((n) => n.endsWith('.json')).sort()) {
  const { kind, room } = JSON.parse(readFileSync(path.join(roomsDir, f), 'utf8')) as { kind: SceneKind; room: RoomData }
  writeFileSync(path.join(analysisDir, f), JSON.stringify(analyzeRoom(room, kind), null, 1) + '\n')
  count++
}
console.log(`wrote ${Object.keys(cases).length} room cases and ${count} analyses to ${root}`)
