# HomeSkan

Native SwiftUI iPhone app (iOS 17+) that scans rooms with RoomPlan, keeps them in groups and exports STL zips or
HomeSku place files. It was split out of HomeSku (github.com/HugoLMTY/HomeSku, a Quasar/three.js app) and works
alone. All code, identifiers and comments are in English; user-facing texts are in English and French.

- `HomeSkanKit/` (Swift package, Foundation only, builds on Linux): room JSON (`Room.swift`), library and groups
  (`Library.swift`, `LibraryStore.swift`), room reading (`RoomAnalyzer.swift`, `Geometry.swift`), STL
  (`StlExport.swift`, `WallPanels.swift`, `StlGeometry.swift`, `GroupStlExport.swift`, `Zip.swift`), HomeSku place
  file (`PlaceFile.swift`). These are ports of HomeSku's `src/lib/room/{analyze,geometry,stl,scene,zip}.ts` and
  `src/lib/place/{place-file,scan-props,layout}.ts`. Keep them equal to HomeSku: the golden fixtures in
  `Tests/HomeSkanKitTests/Fixtures` come from HomeSku's code (`tools/golden/*.ts`). JS details that matter:
  `jsHypot` (V8's Math.hypot), number printing in STL (`%.6e`-like with JS ties), `toFixed(1)`.
- `HomeSkan/` (app, synchronized folder: new files are picked up by Xcode): `Scan/` is the scan screen taken from
  HomeSku's Capacitor plugin unchanged except comments (`RoomScanViewController`, `RoomDraftStore`, `ScanTagger`,
  `ScanTorch`, `ScanLocator`, `RoomSerializer`, `ScanAppearance`); `ScanLauncher` replaces the plugin. `ScanTag` in
  `Scan/ScanTagger.swift` shadows HomeSkanKit's `ScanTag` inside the app (same JSON).
- Disk layout is the old app's: `Application Support/Scans/<id>.json`, `ScanGroups.json`, `Drafts/<uuid>/`.
- Texts: edit `tools/strings.py`, then run it (writes both `Localizable.strings`). `L("key")`, `L("key", n:)` uses
  `key.one` / `key.other`.
- Tests: `cd HomeSkanKit && swift test`, or `tools/swift-test.sh` (Docker). Build check without signing:
  `xcodebuild -project HomeSkan.xcodeproj -scheme HomeSkan -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build`.
- Debug: launch argument `-openScan <id>` opens a scan (screenshots from the simulator).
