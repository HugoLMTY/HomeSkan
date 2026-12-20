<div align="center">

# HomeSkan

**Scan your rooms with the iPhone's LiDAR, keep them in groups, take them out as STL or as a home for HomeSku.**
A native iPhone app that works on its own: no server, no account, nothing leaves the phone until you export it.

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-0A1730.svg?logo=apple)
![SwiftUI](https://img.shields.io/badge/SwiftUI-100%25%20native-F05138.svg?logo=swift&logoColor=white)
![RoomPlan](https://img.shields.io/badge/Apple-RoomPlan%20%2B%20ARKit-8FB4FF.svg)
![STL](https://img.shields.io/badge/export-STL%20%2B%20HomeSku-00F4C4.svg)
![tests](https://img.shields.io/badge/tests-83%20golden%20%26%20unit-brightgreen.svg)
![no cloud](https://img.shields.io/badge/cloud-none-brightgreen.svg)

![HomeSkan: the library with its groups, an L-shaped studio in 3D, a terrace](docs/media/hero.png)

<sub>The library sorted in groups, a room read in 3D with its measures, an outdoor terrace. Demo rooms, French interface.</sub>

</div>

---

Point the iPhone at a room for a minute and Apple's RoomPlan measures its walls, doors, windows and furniture.
**HomeSkan** keeps every scan on the phone, sorts them in groups (a flat, a house, a garden), reads each room
(floor area, ceiling height, walls A, B, C…, furniture) and shows it in 3D. When you need it elsewhere, it comes out as
**STL files** for a 3D printer or a CAD tool, or as a **home for [HomeSku](https://github.com/HugoLMTY/HomeSku)**,
the 3D home viewer that drives Home Assistant lights.

```
iPhone LiDAR ──► RoomPlan scan ──► library & groups ──► room in 3D + measures
                                          │
                                          ├──► STL files (.zip) ──► 3D printer, CAD, Blender
                                          └──► .homesku.json ─────► HomeSku: Import ──► a home
```

## Why

- **Scanned, not drawn.** RoomPlan finds walls, doors, windows, openings and 16 kinds of furniture in a minute per room.
  Objects it does not know (a floor lamp, a plant, a rug) are tagged by hand with a crosshair during the scan.
- **A big room in several goes.** Pause, set the scan aside, come back another day: the iPhone finds the place again
  with the ARKit map it saved (iOS 17), and the new parts join the old ones. The torch helps in a dark corner.
- **Sorted the way you think.** Groups are folders for your scans: make one before scanning into it, move scans
  between groups, rename, delete. Indoor rooms and outdoor areas (a terrace, a garden) live side by side.
- **Measured.** Floor area, length × width, perimeter, ceiling height, volume, shape (rectangular, L-shaped…), each wall
  with its length and its doors and windows, how much floor the furniture takes. Outdoors: the ground area.
- **Ready to print.** One tap gives a `.zip` of STL files in millimetres, closed meshes, one file per part, through the
  iOS share sheet (Files, AirDrop, Mail…). A whole group exports at once, its rooms side by side.
- **Yours, offline.** Scans are JSON files in the app's own folder, kept in the iPhone's backups. No network, no
  account, no tracking: the position is noted at the start of a scan only so HomeSku can place the building on a map.

## What it looks like

<table>
<tr>
<td align="center" width="33%"><img src="docs/media/library.png" width="240" alt="The library"></td>
<td align="center" width="33%"><img src="docs/media/detail-living.png" width="240" alt="A living room in 3D"></td>
<td align="center" width="33%"><img src="docs/media/detail-outdoor.png" width="240" alt="A terrace in 3D"></td>
</tr>
<tr>
<td valign="top"><b>The library.</b> One section per group, then the scans in no group; each row gives the date, the floor area, the walls and the furniture. Swipe to rename or delete, press and hold to move or export. The scan button is grey here: the simulator has no LiDAR.</td>
<td valign="top"><b>A room.</b> The room in 3D, built from the very volumes the STL export writes, ceiling hidden; drag to turn around it. Under it: its measures, its walls with their doors and windows, its furniture, the exports.</td>
<td valign="top"><b>Outdoors.</b> A terrace has no ceiling and no volume: its area is the ground, its one wall is the house front with its door and window, and its garden furniture is counted.</td>
</tr>
</table>

## STL export

![The demo flat exported as STL: a living room and an L-shaped studio, side by side](docs/media/stl-group.png)

<sub>The group "Appartement" exported as STL and rendered as is: walls with their door and window holes, floors, doors,
window panes and every piece of furniture.</sub>

A room gives `<name>-stl.zip`:

```
room.stl                 everything, for a quick look
walls.stl                the walls, 100 mm thick added outside, door and window holes cut out
floor.stl  ceiling.stl   100 mm slabs (no ceiling outdoors)
doors.stl  windows.stl   door leaves and 40 mm window panes, inside their holes
furniture/sofa-1.stl     one closed box per piece of furniture, at its measured size
furniture/chair-2.stl    …
manifest.csv             file, group, category and bounding box (mm) of every file
```

- **ASCII STL, millimetres, Y up**, the same conventions as the example files HomeSku's export was built against.
- **Closed meshes with outward normals**: every edge is shared by two triangles, so slicers take them as solids.
- **One frame for all files**: the room is turned so its long side runs along X, the floor is at Y = 0 and the room is
  centred. Import several files together and they fall into place; `manifest.csv` gives each one's box to recentre it.
- **A group** gives `<group>-stl.zip`: `group.stl` with everything, `rooms/<n>-<room>/…` with the files above for each
  room, and one manifest. Scans of a group have no known position between them, so the rooms are laid side by side
  along X, 1 m apart, in the order they were scanned.

## Into HomeSku

HomeSku's repository: **[HugoLMTY/HomeSku](https://github.com/HugoLMTY/HomeSku)**

*Export the group for HomeSku* (or *Room for HomeSku* on a single room) writes `<name>.homesku.json`, HomeSku's place
file (`seedar-place` version 1). In HomeSku, **Import** in the list of homes turns it into a home: each scan becomes a
room, laid out 1.5 m apart as HomeSku does for new scans, objects tagged during the scan become placed objects
(lamps, plants, rugs) and RoomPlan's stairs become stairs. The position (GPS and compass) travels with each room.

## Built on HomeSku's code, in Swift

HomeSkan grew out of HomeSku's iPhone app, a web page in a Capacitor shell. It is now a native SwiftUI app, and
everything that does not need a camera lives in **HomeSkanKit**, a Swift package that only uses Foundation:

```
 HomeSkan (SwiftUI app, iOS 17+)                         HomeSkanKit (Swift package, Foundation only)
 ┌────────────────────────────────────────┐             ┌──────────────────────────────────────────────┐
 │ Scan/     RoomPlan + ARKit scan screen │── room ───▶ │ Room            RoomPlan JSON, tags          │
 │           pause, drafts, tags, torch   │   JSON      │ Library         scans, groups, files on disk │
 │ Library/  the library on screen        │◀── read ─── │ RoomAnalyzer    outline, areas, walls, items │
 │ Views/    groups, room details, export │◀── files ── │ StlExport, Zip  STL of a room or a group     │
 │ Preview/  3D view (SceneKit)           │             │ PlaceFile       HomeSku home file            │
 └────────────────────────────────────────┘             └──────────────────────────────────────────────┘
        │ Application Support/Scans/<id>.json, ScanGroups.json, Drafts/<id>/ (ARKit maps)
```

HomeSkanKit is a port of HomeSku's TypeScript (`src/lib/room` and `src/lib/place`), and it is held to it: the tests
compare it with files that **HomeSku's own code** wrote (`tools/golden`).

| What | Checked against HomeSku on | How close |
| --- | --- | --- |
| Reading a room | 25 rooms: rotated, square, L-shaped, split walls, missing walls, open corridors, terraces, no walls… | every number within 1e-7 |
| STL files and zip | 4 demo rooms, all files and the manifest | byte for byte |
| HomeSku home file | 4 cases (demo rooms, tags, stairs, a single room) | same JSON, and HomeSku's importer reads it with nothing left out |

The scan screen is the one HomeSku's app used, unchanged, with the same files on disk and the same JSON. So scans kept
by an older HomeSkan build with the same bundle id (`dev.hugolm.homeskan`) are read as they are.

## Build and run

1. Open `HomeSkan.xcodeproj` in Xcode 16 or later.
2. In *Signing & Capabilities*, pick your team if it is not the project's.
3. Run on an iPhone with LiDAR (iPhone 12 Pro or a later Pro, or an iPad Pro). With a free Apple account, trust the
   developer on the phone the first time: *Settings > General > VPN & Device Management*.

In the simulator everything works but scanning: *Settings > Demo rooms* adds ready-made rooms to try the details and
the exports, and `tools/sim-seed.py` fills the library with demo rooms in two groups.

## Tests

```sh
cd HomeSkanKit && swift test     # on a Mac: 83 tests
tools/swift-test.sh              # anywhere with Docker (swift:6.0-noble), no Mac needed
```

To write the expected files again from a HomeSku checkout:
`cd tools/golden && HOMESKU_SRC=<HomeSku> node --experimental-strip-types --import ./reg.mjs <rooms|analysis|stl|place>.ts <fixtures dir>`.

## Layout

```
HomeSkan.xcodeproj
HomeSkan/
  App/          entry point
  Library/      LibraryModel: scanning, groups, exports
  Views/        library, room details, settings, theme
  Preview/      the 3D view
  Scan/         the full-screen RoomPlan scan screen, drafts, tags, torch, position
  en.lproj/     English texts  ┐ written by tools/strings.py
  fr.lproj/     French texts   ┘
  Resources/    demo rooms
HomeSkanKit/    Swift package: Sources/ and Tests/ (with Fixtures/ from HomeSku)
tools/          swift-test.sh, golden/, strings.py, sim-seed.py
docs/media/     the pictures of this page
```

## Status

Built with Xcode 26 for iOS 17+, runs in the simulator and installs on an iPhone. The reading of rooms and both
exports are checked against HomeSku as above. Still to try on a real phone: a full scan with pause and resume, and the
exports opened in a slicer and in HomeSku. Not ported yet from HomeSku's app: updating part of a finished scan.

## HomeSku and Seedar

HomeSkan is the iPhone side of a family: [HomeSku](https://github.com/HugoLMTY/HomeSku) shows the home in 3D and drives
its lights through Home Assistant, and HomeSku itself comes from Seedar. HomeSkan needs neither of them: it only
shares their file formats.
