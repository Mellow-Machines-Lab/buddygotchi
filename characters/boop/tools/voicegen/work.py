"""Build the lines Boop says while an agent works, offline, using the board's voice format."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys

import voicegen as vg


def build(dest: Path) -> None:
    bank = vg.BANK.parent / 'boop-work-v1'
    plan = json.loads((bank / 'plans/collection.json').read_text())
    styles = json.loads((vg.BANK / 'plans/addresses.json').read_text())['styles']
    deliveries = json.loads((vg.BANK / 'plans/sentences.json').read_text())['deliveries']
    entries = {e['id']: e for e in plan['entries']}
    recordings = json.loads((bank / 'manifest.json').read_text())['recordings']
    records = {r['id']: r for r in recordings}
    scripts = vg.collection(plan, styles)
    if len(records) != len(recordings) or set(records) != {s['id'] for s in scripts}:
        raise ValueError('Work recordings do not match the collection')

    takes, clips, mouths = [], [], []
    for s in scripts:
        r = records[s['id']]
        e = entries[s['entry']]
        f = r['files'][vg.TEXTURE]
        if (r['script'] != s['script'] or r['delivery'] != s['delivery'] or r['entryId'] != e['id']
                or hashlib.sha256((bank / f['path']).read_bytes()).hexdigest() != f['sha256']):
            raise ValueError(f"Stale work take {r['id']}")
        clip, mouth = vg.convert(f['path'], bank)
        if not (300 <= len(clip) * 1000 // vg.RATE <= 2300 and any(mouth)):
            raise ValueError(f"Check work take {r['id']}")
        takes.append(dict(id=r['id'], text=vg.text(e), kind=e['workKind'], delivery=r['delivery']))
        clips.append(clip)
        mouths.append(mouth)

    version = vg.version(takes, clips, mouths)
    vg.write_pack(dest / 'work.bin', version, takes, clips, mouths)
    # As for the bank's two-delivery replies, the flat take also covers
    # the glum faces. The board's normal status replies stay separate.
    routes = {t['id']: [t['kind'], t['delivery']] for t in takes}
    index = dict(version=version, bright=deliveries['B']['faces'], routes=routes)
    (dest / 'work.json').write_text(json.dumps(index, indent=2) + '\n')
    print(f"Fleet work voice {version}, {len(takes)} takes")


if __name__ == '__main__':
    build(Path(sys.argv[1]))
