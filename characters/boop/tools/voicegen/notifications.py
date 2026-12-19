"""Build the Mac-only notification takes from Boop's offline voice bank."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import re
import sys

import voicegen as vg


def build(dest: Path) -> None:
    bank = Path(__file__).resolve().parents[2] / 'design/assets/boop-notifications-v1'
    scripts = json.loads((bank / 'plans/notifications.json').read_text())
    rows = json.loads((bank / 'manifest.json').read_text())['recordings']
    recordings = {row['id']: row for row in rows}
    if len(recordings) != len(rows) or len(scripts) != len(rows) or set(recordings) != {s['id'] for s in scripts}:
        raise ValueError('Notification recordings do not match the plan')
    samples, index = bytearray(), []
    for line in scripts:
        name = line['id']
        kind, delivery = line['kind'], line['delivery']
        if kind not in ('mail', 'meeting', 'invitation', 'cancelled', 'reminder', 'briefing'):
            raise ValueError('Unknown notification')
        if not re.fullmatch(r'notice\.' + kind + r'\.[a-z]+__' + re.escape(delivery), name):
            raise ValueError('Invalid notification take')
        explicit = name == 'notice.mail.explicit__excited'
        if line['explicit'] is not explicit or ('.explicit__' in name) != explicit:
            raise ValueError('Explicit recordings are restricted to the mail cue')
        row = recordings[name]
        source = row['files'][vg.TEXTURE]
        if (row['script'] != line['script'] or row['delivery'] != delivery or
                source['path'] != 'audio-pcm8/robot-soft/' + name + '.wav' or
                hashlib.sha256((bank / source['path']).read_bytes()).hexdigest() != source['sha256']):
            raise ValueError('Stale notification recording: ' + name)
        clip, mouth = vg.convert(source['path'], bank)
        if not (vg.RATE == 11025 and 300 <= len(clip)*1000 // vg.RATE <= 6000 and any(mouth)):
            raise ValueError('Bad notification recording: ' + name)
        index.append(dict(id=name, kind=kind, offset=len(samples), length=len(clip), explicit=explicit))
        samples.extend(clip)
    (dest / 'notifications.bin').write_bytes(samples)
    (dest / 'notifications.json').write_text(json.dumps(index, separators=(',', ':')) + '\n')


if __name__ == '__main__':
    build(Path(sys.argv[1]))
