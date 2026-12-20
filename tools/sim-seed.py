#!/usr/bin/env python3
"""Fills a HomeSkan data folder with HomeSku's demo rooms, in two groups, for trying the app in the simulator.

    python3 tools/sim-seed.py "$(xcrun simctl get_app_container booted dev.hugolm.homeskan data)/Library/Application Support"

Writes Scans/<id>.json and ScanGroups.json there (the app's own layout) and prints the scan ids."""
import json
import os
import sys

here = os.path.dirname(os.path.abspath(__file__))
target = sys.argv[1] if len(sys.argv) > 1 else sys.exit(__doc__)
demos = {d['id']: d for d in json.load(open(os.path.join(here, '..', 'HomeSkan', 'Resources', 'DemoRooms.json')))}

groups = [
    {'id': 'gdemoflat', 'name': 'Appartement', 'createdAt': '2026-12-20T09:00:00.000Z'},
    {'id': 'gdemogarden', 'name': 'Jardin', 'createdAt': '2026-12-20T09:01:00.000Z'},
]
scans = [
    ('sdemoliving', 'demo-living-room', 'Salon', 'gdemoflat', '2026-12-20T10:00:00.000Z'),
    ('sdemostudio', 'demo-studio', 'Studio en L', 'gdemoflat', '2026-12-20T10:05:00.000Z'),
    ('sdemoterrace', 'demo-terrace', 'Terrasse', 'gdemogarden', '2026-12-20T10:10:00.000Z'),
    ('sdemohall', 'demo-hall', 'Grande salle', None, '2026-12-20T10:15:00.000Z'),
]
os.makedirs(os.path.join(target, 'Scans'), exist_ok=True)
for scan_id, demo, name, group, at in scans:
    d = demos[demo]
    scan = {'id': scan_id, 'name': name, 'capturedAt': at, 'source': 'roomplan', 'kind': d['kind'], 'room': d['room']}
    if group:
        scan['groupId'] = group
    with open(os.path.join(target, 'Scans', f'{scan_id}.json'), 'w') as f:
        json.dump(scan, f)
with open(os.path.join(target, 'ScanGroups.json'), 'w') as f:
    json.dump(groups, f)
print(' '.join(s[0] for s in scans))
