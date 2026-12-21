"""Build the Mac Fleet's optional work sounds offline, using the board's voice format."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys

import voicegen as vg


def expressions(wanted: set[str]) -> dict[str, tuple[str, bytes, bytes]]:
    """Copy selected takes, including their mouth frames, exactly as Boop plays them."""
    data = (vg.PACK_DIR / vg.PACK).read_bytes()
    magic, version, count, step, index, rate, ms = vg.HEADER.unpack_from(data)
    if (magic, step, index, rate, ms) != (vg.MAGIC, vg.RECORD.size, vg.HEADER.size, vg.RATE, vg.MOUTH_MS):
        raise ValueError('Unexpected Boop voice format')
    if version.rstrip(b'\0').decode() != (vg.PACK_DIR / vg.TABLE).read_text().splitlines()[2]:
        raise ValueError('Boop voice and take list have different versions')
    sounds = {}
    for i in range(count):
        key, text, at, size, mouth, frames = vg.RECORD.unpack_from(data, index + i * step)
        take = key.rstrip(b'\0').decode()
        if take not in wanted:
            continue
        if take in sounds or mouth < index + count * step or mouth + frames != at or at + size > len(data):
            raise ValueError(f'Invalid Boop voice record {take}')
        sounds[take] = text.rstrip(b'\0').decode(), data[at:at + size], data[mouth:at]
    if missing := wanted - sounds.keys():
        raise ValueError(f'Missing Boop work sounds: {sorted(missing)}')
    return sounds


def build(dest: Path) -> None:
    bank = vg.BANK.parent / 'boop-work-v1'
    plan = json.loads((bank / 'plans/collection.json').read_text())
    groups = json.loads((bank / 'plans/expressions.json').read_text())
    styles = json.loads((vg.BANK / 'plans/addresses.json').read_text())['styles']
    deliveries = json.loads((vg.BANK / 'plans/sentences.json').read_text())['deliveries']
    entries = {e['id']: e for e in plan['entries']}
    recordings = json.loads((bank / 'manifest.json').read_text())['recordings']
    records = {r['id']: r for r in recordings}
    scripts = vg.collection(plan, styles)
    if len(records) != len(recordings) or set(records) != {s['id'] for s in scripts}:
        raise ValueError('Work recordings do not match the collection')

    # Keep checking the original recordings. Only the short "On it!" comes
    # from this collection. Every other sound comes from Boop's voice card.
    sounds = {}
    for s in scripts:
        r = records[s['id']]
        e = entries[s['entry']]
        f = r['files'][vg.TEXTURE]
        if (r['script'] != s['script'] or r['delivery'] != s['delivery'] or r['entryId'] != e['id']
                or hashlib.sha256((bank / f['path']).read_bytes()).hexdigest() != f['sha256']):
            raise ValueError(f"Stale work take {r['id']}")
        if r['id'] in groups['start']:
            sounds[r['id']] = vg.text(e), *vg.convert(f['path'], bank)
    if set(sounds) != set(groups['start']) or any(text != 'On it!' for text, _, _ in sounds.values()):
        raise ValueError('Check the work start recordings')

    routes = {key: [group, key.rsplit('__', 1)[1]] for group, ids in groups.items() for key in ids}
    if len(routes) != sum(map(len, groups.values())):
        raise ValueError('Duplicate work sound')
    sounds.update(expressions(routes.keys() - sounds.keys()))
    takes, clips, mouths = [], [], []
    for key in routes:
        text, clip, mouth = sounds[key]
        if not (300 <= len(clip) * 1000 // vg.RATE <= 2300 and any(mouth)):
            raise ValueError(f'Check work take {key}')
        takes.append(dict(id=key, text=text))
        clips.append(clip)
        mouths.append(mouth)

    version = vg.version(takes, clips, mouths)
    vg.write_pack(dest / 'work.bin', version, takes, clips, mouths)
    kinds = sorted({e['workKind'] for e in entries.values()})
    index = dict(version=version, bright=deliveries['B']['faces'], kinds=kinds, routes=routes)
    (dest / 'work.json').write_text(json.dumps(index, indent=2) + '\n')
    print(f"Fleet work voice {version}, {len(takes)} takes")


if __name__ == '__main__':
    build(Path(sys.argv[1]))
