// Writes the room fixtures every golden test reads: HomeSku's demo rooms, as RoomPlan JSON.
// Run from this folder with HomeSku's sources at $HOMESKU_SRC:
//   node --experimental-strip-types --no-warnings --import ./reg.mjs rooms.ts <fixtures dir>
import { mkdirSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { buildDemoRoom, DEMO_ROOMS } from 'src/lib/room/demo'

const out = path.join(process.argv[2] ?? '.', 'rooms')
mkdirSync(out, { recursive: true })
for (const demo of DEMO_ROOMS) {
  const file = { kind: demo.kind, room: buildDemoRoom(demo.id) }
  writeFileSync(path.join(out, `demo-${demo.id}.json`), JSON.stringify(file, null, 1) + '\n')
}
console.log(`wrote ${DEMO_ROOMS.length} rooms to ${out}`)
