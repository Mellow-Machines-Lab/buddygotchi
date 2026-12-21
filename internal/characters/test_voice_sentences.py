"""Boop's recorded voice (characters/CHARACTER.md §8): voicegen files a
sentence's recordings in the voice and its table with no other change, a
word's in every face, and record.py builds its requests and picks its takes
as the plan says. On a small fake bank and a stub, never the API."""
import hashlib
import io
import json
import os
import struct
import sys
import tempfile
import unittest
import wave
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "characters" / "boop" / "tools" / "voicegen"))
import record  # noqa: E402
import voicegen  # noqa: E402

PLAN = {
    "voiceId": "voice-x", "modelId": "model-y",
    "deliveries": {
        "B": {"name": "bright", "mood": "happy", "tag": "[cheerfully]", "faces": ["happy", "proud"], "direction": "Bright."},
        "F": {"name": "flat", "mood": "calm", "tag": "[calmly]", "faces": ["calm"], "direction": "Flat."},
        "G": {"name": "glum", "mood": "sad", "tag": "[tiredly]", "faces": ["sad", "grumpy"], "direction": "Glum."},
    },
    "sentences": [
        {"id": "win.all-yours", "tier": 1, "when": "win", "spoken": "Done! All yours.", "kind": "phrase", "deliveries": ["B"]},
        {"id": "upset.it-broke", "tier": 1, "when": "a turn failed", "spoken": "Aw. It broke.", "kind": "phrase", "deliveries": ["B", "G"]},
        {"id": "upset.shit", "tier": 2, "when": "swearing", "spoken": "Oh, shit. It broke.", "kind": "swear", "deliveries": ["G"]},
    ],
}

ADDRESS = {
    "titles": {"majesty": "Your Majesty", "bro": "Bro"},
    "styles": {"happy": ["excited", "Hello, @!", "Thank you, @.", "Done, @!"]},
}
COLLECTION = {
    "activeTitles": ["majesty"],
    "entries": [
        {"id": "sentence.globe.win.ja001", "text": "Yatta!", "spoken": "やった！", "language": "ja",
         "meaning": "win", "kind": "sentence", "part": "sentence", "faces": ["happy"]},
        {"id": "word.mix.huh.en005", "text": "Repeat?", "meaning": "huh",
         "kind": "word", "part": "reply", "faces": ["happy"]},
        {"id": "nonverbal.mix.win.en003", "text": "Whee", "meaning": "win",
         "kind": "nonverbal", "part": "skit", "faces": ["happy"]},
    ],
}


def tone(path: Path, seconds: float = 0.6) -> None:
    """A short 8-bit, 11.025 kHz WAV with a sound in it."""
    path.parent.mkdir(parents=True, exist_ok=True)
    n = int(11025 * seconds)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(11025)
        w.writeframes(bytes(128 + (40 if (i // 20) % 2 else -40) for i in range(n)))


class VoicegenTests(unittest.TestCase):
    def bank(self, root: Path, files: bool = True) -> Path:
        bank = root / "bank"
        (bank / "plans").mkdir(parents=True)
        (bank / "plans" / "sentences.json").write_text(json.dumps(PLAN))
        (bank / "dictionary.json").write_text(json.dumps({"entries": []}))
        recs = []
        for sid, delivery, mood in [("win.all-yours", "B", "happy"), ("upset.it-broke", "G", "sad")]:
            rid = f"sentence.{sid}__{mood}"
            path = f"audio-pcm8/robot-soft/{rid}.wav"
            tone(bank / path)
            recs.append({"id": rid, "entryId": f"sentence.{sid}", "delivery": delivery, "mood": mood,
                         "files": {"robot-soft": {"path": path}} if files else {}})
        (bank / "manifest.json").write_text(json.dumps({"recordings": recs}))
        return bank

    def test_a_recorded_sentence_goes_in_both_files(self):
        """A sentence's recording is a take of part sentence, its meaning
        the sentence's id, its text the spoken words, playing in its
        delivery's faces; and it's in the voice file."""
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            bank, pack = self.bank(root), root / "pack"
            ver, takes, clips, said = voicegen.build(bank, pack, complete=False)
            rows = [line.split("\t") for line in (pack / voicegen.TABLE).read_text().splitlines() if "\t" in line]
            self.assertEqual(sorted((r[0], r[1], r[2], r[3], r[4], r[5]) for r in rows), [
                ("sentence.upset.it-broke__sad", "Aw. It broke", "sentence", "upset.it-broke", "phrase", "sad grumpy"),
                ("sentence.win.all-yours__happy", "Done! All yours", "sentence", "win.all-yours", "phrase", "happy proud"),
            ])
            blob = (pack / voicegen.PACK).read_bytes()
            self.assertEqual(blob[:8], voicegen.MAGIC)
            self.assertEqual(struct.unpack_from("<I", blob, 24)[0], 2, "two takes in the voice file")
            self.assertIn(ver, (pack / voicegen.TABLE).read_text())

    def test_a_sentence_without_its_texture_stops_the_build(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            with self.assertRaises(SystemExit) as stop:
                voicegen.build(self.bank(root, files=False), root / "pack", complete=False)
            self.assertIn("robot-soft", str(stop.exception))

    def test_a_take_longer_than_the_board_plays_stops_the_build(self):
        """The board loads a take of at most MAX_FRAMES mouth frames and
        says nothing for a longer one, so voicegen refuses it."""
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            bank = self.bank(root)
            tone(bank / "audio-pcm8/robot-soft/sentence.win.all-yours__happy.wav",
                 seconds=(voicegen.MAX_FRAMES + 20) * voicegen.MOUTH_MS / 1000)
            with self.assertRaises(SystemExit) as stop:
                voicegen.build(bank, root / "pack", complete=False)
            self.assertIn("sentence.win.all-yours__happy", str(stop.exception))

    def test_exact_faces_and_title_filter_apply_to_the_table_and_binary(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            bank, pack = self.bank(root), root / "pack"
            (bank / "plans/addresses.json").write_text(json.dumps(ADDRESS))
            (bank / "plans/collection.json").write_text(json.dumps(COLLECTION))
            manifest = bank / "manifest.json"
            recs = json.loads(manifest.read_text())["recordings"]
            for t in voicegen.addresses(ADDRESS) + voicegen.collection(COLLECTION, ADDRESS["styles"]):
                path = f"audio-pcm8/robot-soft/{t['id']}.wav"
                tone(bank / path)
                recs.append({"id": t["id"], "entryId": t["entry"], "delivery": t["delivery"], "mood": t["mood"],
                             "sourceBatch": t["batch"], "script": t["script"], "files": {"robot-soft": {"path": path}}})
            manifest.write_text(json.dumps({"recordings": recs}))
            ver, takes, clips, said = voicegen.build(bank, pack, complete=False)
            blob = (pack / voicegen.PACK).read_bytes()
            self.assertEqual(struct.unpack_from("<I", blob, 24)[0], 8)
            self.assertIn(b"address.majesty.", blob)
            self.assertNotIn(b"address.bro.", blob)
            self.assertIn("address.bro.", manifest.read_text())
            self.assertNotIn("address.bro.", (pack / voicegen.TABLE).read_text())
            table = {t["id"]: (t["text"], t["part"], t["meaning"], t["kind"], t["faces"]) for t in said}
            self.assertEqual(table["sentence.globe.win.ja001__happy"],
                             ("Yatta!", "sentence", "globe.win.ja001", "phrase", ["happy"]))
            self.assertEqual(table["word.mix.huh.en005__happy"], ("Repeat?", "reply", "huh", "word", ["happy"]))
            self.assertEqual(table["nonverbal.mix.win.en003__happy"], ("Whee", "skit", "win", "sound", ["happy"]))
            self.assertEqual(len(table), len(said))
            self.assertEqual(len(table), len(takes))
            # A changed script or missing take must fail before either output is replaced.
            for bad in [recs[:-1], recs + recs[-1:], recs[:-1] + [dict(recs[-1], script="Wrong")],
                        recs[:-1] + [dict(recs[-1], mood="calm")]]:
                manifest.write_text(json.dumps({"recordings": bad}))
                with self.assertRaises(SystemExit):
                    voicegen.build(bank, pack, complete=False)
                self.assertEqual((pack / voicegen.PACK).read_bytes(), blob)
                self.assertIn(ver, (pack / voicegen.TABLE).read_text())

    def test_the_real_plan_is_tiers_one_and_two(self):
        """The bank's plan: 86 sentences, each delivery one of the three,
        every face it plays in one of Boop's, every sentence named by a
        line of signs.md, and every such line's sentence in the plan."""
        plan = json.loads((voicegen.BANK / "plans" / "sentences.json").read_text())
        ids = [s["id"] for s in plan["sentences"]]
        self.assertEqual(len(ids), 86)
        self.assertEqual(len(set(ids)), 86)
        self.assertEqual(sorted(plan["deliveries"]), ["B", "F", "G"])
        signs = (voicegen.PACK_DIR / "steering" / "signs.md").read_text()
        named = {part[len("take="):].rstrip("]") for line in signs.splitlines() if line.startswith("- ") for part in line.split() if part.startswith("take=")}
        extra = json.loads((voicegen.BANK / "plans/collection.json").read_text())
        more = {e["id"].removeprefix("sentence.") for e in extra["entries"] if e["part"] == "sentence"}
        self.assertEqual(named, set(ids) | more)
        faces = {m["id"] for m in json.loads((voicegen.PACK_DIR / "character.json").read_text())["moods"]}
        self.assertEqual(sorted(d["mood"] for d in plan["deliveries"].values()), ["calm", "happy", "sad"], "the takes' ids end in these")
        covered = set().union(*(d["faces"] for d in plan["deliveries"].values()))
        self.assertTrue(faces <= covered, f"faces no delivery plays in: {faces - covered}")
        for s in plan["sentences"]:
            self.assertLessEqual(len(s["spoken"].encode()), voicegen.TEXT_BYTES - 1, s["id"])

    def test_each_address_has_its_own_recording_per_face_and_moment(self):
        """Check Call me against the plan, both WAVs and the Mac's table."""
        bank = voicegen.BANK
        plan = json.loads((bank / "plans" / "addresses.json").read_text())
        ordinary = json.loads((bank / "plans" / "sentences.json").read_text())
        faces = {face for d in ordinary["deliveries"].values() for face in d["faces"]}
        self.assertEqual(len(faces), 22)
        self.assertEqual(set(plan["styles"]), faces)
        self.assertEqual(set(plan["titles"].values()), {
            "Your Majesty", "Boss", "Bro", "Bruh", "My Man", "Master", "Captain", "Chief",
            "Coach", "Legend", "Champ", "Bestie", "Fam", "Big Dawg", "Darling", "Sweetheart",
        })
        self.assertEqual(len(plan["titles"]), 16)
        moments = ("welcome", "thanks", "finish")
        expected = {f"sentence.address.{slug}.{moment}__{face}"
                    for slug in plan["titles"] for moment in moments for face in faces}
        takes = voicegen.addresses(plan)
        self.assertCountEqual((t["id"] for t in takes), expected)
        recs = json.loads((bank / "manifest.json").read_text())["recordings"]
        recorded = {r["id"]: r for r in recs if r["id"].startswith("sentence.address.")}
        self.assertEqual(set(recorded), expected)
        rows = [line.split("\t") for line in (voicegen.PACK_DIR / voicegen.TABLE).read_text().splitlines()
                if line.startswith("sentence.address.")]
        active = json.loads((bank / "plans/collection.json").read_text())["activeTitles"]
        self.assertCountEqual(active, ["majesty", "boss", "bro", "bruh", "my-man", "master", "captain", "bestie"])
        self.assertCountEqual((row[0] for row in rows), [rid for rid in expected if rid.split(".")[2] in active])
        table = {row[0]: row for row in rows}
        for take in takes:
            rid = take["id"]
            entry, face = rid.split("__")
            _, _, slug, moment = entry.split(".")
            title = plan["titles"][slug]
            tag, *templates = plan["styles"][face]
            original = plan["existing"].get(slug, {}).get(f"{moment}-{face}")
            script = original or f"[{tag}] " + templates[moments.index(moment)].replace("@", title)
            spoken = script.split("] ", 1)[1]
            self.assertIn(title, spoken, rid)
            self.assertNotIn("@", spoken, rid)
            self.assertLess(len(rid.encode("ascii")), voicegen.ID_BYTES)
            self.assertLess(len(spoken.encode("ascii")), voicegen.TEXT_BYTES)
            self.assertEqual((take["entry"], take["sentence"], take["delivery"], take["mood"], take["script"], take["spoken"]),
                             (entry, entry[len(voicegen.SENTENCE):], face, face, script, spoken), rid)
            rec = recorded[rid]
            self.assertEqual((rec["entryId"], rec["delivery"], rec["mood"], rec["script"]), (entry, face, face, script), rid)
            if slug in active:
                self.assertEqual(table[rid][1:7], [voicegen.text({"text": spoken}), "sentence", take["sentence"], "phrase", face, ""], rid)
            for texture in ("original", "robot-soft"):
                file = rec["files"][texture]
                self.assertEqual(file["path"], f"audio-pcm8/{texture}/{rid}.wav")
                wav = (bank / file["path"]).read_bytes()
                self.assertEqual(len(wav), file["bytes"], file["path"])
                self.assertEqual(hashlib.sha256(wav).hexdigest(), file["sha256"], file["path"])

    def test_collection_matches_the_manifest_and_the_active_pack(self):
        """The source bank retains every title. The shipped files agree on
        one smaller set of IDs and the new words have no face fallback."""
        bank = voicegen.BANK
        plan = json.loads((bank / "plans/collection.json").read_text())
        address = json.loads((bank / "plans/addresses.json").read_text())
        entries = {e["id"]: e for e in plan["entries"]}
        # Review what the voice actually says, including when a take keeps its ID.
        greetings = [e["spoken"] for e in entries.values()
                     if e["meaning"] == "back" and e.get("language", "en") != "en"]
        self.assertCountEqual(greetings, ["Coucou !", "¡Hola, hola!", "やっほー！"])
        planned = voicegen.collection(plan, address["styles"])
        self.assertEqual(len(planned), 2979)
        self.assertEqual({t["mood"] for t in planned}, set(address["styles"]))
        records = json.loads((bank / "manifest.json").read_text())["recordings"]
        self.assertEqual(len(records), 4592)
        self.assertEqual(len({r["id"] for r in records}), len(records))
        recs = {r["id"]: r for r in records if r["sourceBatch"] == "collection"}
        self.assertCountEqual(recs, [t["id"] for t in planned])
        lines = (voicegen.PACK_DIR / voicegen.TABLE).read_text().splitlines()
        rows = [line.split("\t") for line in lines if "\t" in line]
        table = {row[0]: row for row in rows}
        self.assertCountEqual([r[0] for r in rows if r[0] in recs], recs)
        blob = (voicegen.PACK_DIR / voicegen.PACK).read_bytes()
        magic, version, count, step, index, rate, ms = voicegen.HEADER.unpack_from(blob)
        self.assertEqual((magic, step, rate, ms), (voicegen.MAGIC, voicegen.RECORD.size, voicegen.RATE, voicegen.MOUTH_MS))
        self.assertEqual(version.rstrip(b"\0").decode(), lines[2])
        self.assertEqual(count, 4064)
        packed = [voicegen.RECORD.unpack_from(blob, index + i * step)[0].rstrip(b"\0").decode() for i in range(count)]
        self.assertEqual(packed, sorted(table))
        for t in planned:
            rid, e = t["id"], entries[t["entry"]]
            rec, row = recs[rid], table[rid]
            self.assertEqual((rec["entryId"], rec["delivery"], rec["mood"], rec["script"]),
                             (e["id"], t["mood"], t["mood"], t["script"]), rid)
            meaning = t["sentence"] if e["part"] == "sentence" else e["meaning"]
            kind = {"sentence": "phrase", "nonverbal": "sound"}.get(e["kind"], e["kind"])
            moods = row[5].split()
            self.assertEqual(row[1:5], [voicegen.text(e), e["part"], meaning, kind], rid)
            self.assertEqual(row[6], "", rid)
            if e["part"] == "nudge":
                self.assertEqual(moods[0], t["mood"])
                self.assertTrue(300 <= int(row[7]) <= 1250)
            else:
                self.assertEqual(moods, [t["mood"]], rid)
            for texture in ("original", "robot-soft"):
                file = rec["files"][texture]
                self.assertEqual(file["path"], f"audio-pcm8/{texture}/{rid}.wav")
                wav = (bank / file["path"]).read_bytes()
                self.assertEqual(len(wav), file["bytes"], file["path"])
                self.assertEqual(hashlib.sha256(wav).hexdigest(), file["sha256"], file["path"])


    def test_nudge_pair_covers_each_face_once_and_cannot_be_an_ordinary_reply(self):
        bank = voicegen.BANK / "plans"
        styles = json.loads((bank / "addresses.json").read_text())["styles"]
        entries = json.loads((bank / "collection.json").read_text())["entries"]
        lines = [e for e in entries if e["part"] == "nudge"]
        self.assertEqual(len(lines), 50)
        table = (voicegen.PACK_DIR / voicegen.TABLE).read_text().splitlines()
        rows = {row[0]: row[5].split() for row in (line.split("\t") for line in table)
                if len(row) == 8 and row[2] == "nudge"}
        self.assertEqual(len(rows), 100)
        for kind in ["approve", "question", "plan", "shared"]:
            scripts = [e for e in lines if e["meaning"] == kind]
            self.assertEqual(len({e["text"] for e in scripts}), 14 if kind == "shared" else 12)
            for entry in scripts:
                calm, lively = (rows[entry["id"] + "__" + face] for face in entry["faces"])
                self.assertCountEqual(calm + lively, styles.keys())
                self.assertIn("happy", lively)
                self.assertIn("curious", lively if kind in ("question", "plan") else calm)
                self.assertIn("sad", calm)
        for change in [{"faces": ["calm"]}, {"part": "reply"}, {"part": "skit"}]:
            with self.assertRaises(ValueError):
                voicegen.collection({"entries": [{**lines[0], **change}]}, styles)


class WordTests(unittest.TestCase):
    """A word a reply or a skit says is recorded flat and in the delivery
    its first meaning leans to; its flat take fills in for the delivery it
    lacks. A sentence plays only as recorded."""

    DELIVERIES = {"B": {"faces": ["happy", "proud"]}, "F": {"faces": ["calm"]}, "G": {"faces": ["sad", "grumpy"]}}

    def test_a_word_is_recorded_flat_and_as_it_leans(self):
        dictionary = {"entries": [
            {"id": "word.talk-yes.yes", "text": "Yes", "category": "word", "intent": "talk.yes", "explicit": False},
            {"id": "nonverbal.frustration.tsk", "text": "Tsk...", "category": "nonverbal", "intent": "frustration", "explicit": False},
            {"id": "word.idle.zzz", "text": "Zzz", "category": "word", "intent": "idle", "explicit": False},
        ]}
        self.assertEqual(voicegen.words(dictionary), [
            {"id": "word.talk-yes.yes", "spoken": "Yes", "deliveries": ["F", "B"]},
            {"id": "nonverbal.frustration.tsk", "spoken": "Tsk...", "deliveries": ["F", "G"]},
        ], "a yes leans bright, a no glum; a word nothing says isn't recorded")

    def test_a_words_flat_take_fills_in_where_a_sentences_does_not(self):
        word, sentence = {"entryId": "word.talk-yes.yes"}, {"entryId": "sentence.win.all-yours"}
        self.assertEqual(voicegen.faces({**word, "delivery": "F"}, self.DELIVERIES, {"F", "B"}), ["calm", "sad", "grumpy"])
        self.assertEqual(voicegen.faces({**word, "delivery": "B"}, self.DELIVERIES, {"F", "B"}), ["happy", "proud"])
        self.assertEqual(voicegen.faces({**sentence, "delivery": "F"}, self.DELIVERIES, {"F", "B"}), ["calm"])

    def test_the_bank_has_every_word_as_planned(self):
        """The real manifest: each word's takes are the deliveries `words`
        gives it, plus the ordinary sentences and the optional addresses."""
        bank = voicegen.BANK
        recs = [r for r in json.loads((bank / "manifest.json").read_text())["recordings"] if r["sourceBatch"] != "collection"]
        words = {w["id"]: sorted(w["deliveries"]) for w in voicegen.words(json.loads((bank / "dictionary.json").read_text()))}
        recorded = {}
        for r in recs:
            recorded.setdefault(r["entryId"], []).append(r["delivery"])
        self.assertEqual({e: sorted(d) for e, d in recorded.items() if not e.startswith(voicegen.SENTENCE)}, words)
        plan = json.loads((bank / "plans" / "sentences.json").read_text())
        self.assertEqual({e: sorted(d) for e, d in recorded.items()
                          if e.startswith(voicegen.SENTENCE) and not e.startswith("sentence.address.")},
                         {voicegen.SENTENCE + s["id"]: sorted(s["deliveries"]) for s in plan["sentences"]})
        self.assertEqual(sum(not r["entryId"].startswith("sentence.address.") for r in recs), 557)
        self.assertEqual(len(recs), 1613)
        self.assertEqual(len({r["id"] for r in recs}), len(recs))


class RecordTests(unittest.TestCase):
    def test_collection_is_tier_five_with_an_exact_face_and_spoken_script(self):
        plan = dict(PLAN, addresses=ADDRESS, collection=COLLECTION)
        before = record.takes(plan, 4)
        self.assertTrue(all(t["tier"] < 5 for t in before))
        fresh = record.pick(plan, 5, {t["id"] for t in before}, [], [])
        self.assertEqual([t["script"] for t in fresh], ["[excited] やった！", "[excited] Repeat?", "[excited] Whee."])
        self.assertEqual([t["sentence"] for t in fresh], ["globe.win.ja001", "word.mix.huh.en005", "nonverbal.mix.win.en003"])
        self.assertTrue(all(t["batch"] == "collection" and t["mood"] == t["delivery"] == "happy" for t in fresh))
        self.assertEqual(record.pick(plan, 5, {t["id"] for t in before + fresh}, [], []), [])
        self.assertEqual(record.pick(plan, 5, set(), ["globe.win.ja001"], []), fresh[:1])
        self.assertEqual(record.pick(plan, 5, set(), ["word.mix.huh.en005"], []), fresh[1:2])

    def test_invalid_tier_five_routes_and_repeated_ids_stop_before_recording(self):
        e = COLLECTION["entries"][1]
        for bad in ({"part": "skit"}, {"meaning": "unhush"}, {"faces": []}, {"faces": ["happy", "happy"]},
                    {"faces": ["unknown"]}, {"text": "やった！"}, {"text": "x" * 36}, {"kind": "sentence"},
                    {"id": "word../tmp/x"}, {"id": "word.mix.huh." + "x" * 60}):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                voicegen.collection({"entries": [dict(e, **bad)]}, ADDRESS["styles"])
        with self.assertRaises(ValueError):
            voicegen.collection({"entries": [e, e]}, ADDRESS["styles"])
        for titles in [["unknown"], ["bro", "bro"]]:
            with self.assertRaises(ValueError):
                voicegen.active_titles({"activeTitles": titles}, ADDRESS["titles"])

    def test_the_takes_and_their_requests(self):
        takes = record.takes(PLAN, 1)
        self.assertEqual([t["id"] for t in takes],
                         ["sentence.win.all-yours__happy", "sentence.upset.it-broke__happy", "sentence.upset.it-broke__sad"])
        r = record.request(takes[2], "sk-test", PLAN["voiceId"], PLAN["modelId"])
        self.assertEqual(r.full_url, "https://api.elevenlabs.io/v1/text-to-speech/voice-x?output_format=mp3_44100_128")
        self.assertEqual(r.get_method(), "POST")
        self.assertEqual(r.get_header("Xi-api-key"), "sk-test")
        body = json.loads(r.data)
        self.assertEqual(set(body), {"text", "model_id", "seed"}, "only the script, the model and a seed")
        self.assertEqual(body["text"], "[tiredly] Aw. It broke.")
        self.assertEqual(body["model_id"], "model-y")
        self.assertEqual(body["seed"], 42, "the bank's seed")

    def test_what_a_run_records(self):
        have = {"sentence.win.all-yours__happy"}
        ids = lambda todo: [t["id"] for t in todo]
        self.assertEqual(ids(record.pick(PLAN, 1, have, [], [])), ["sentence.upset.it-broke__happy", "sentence.upset.it-broke__sad"],
                         "what's recorded is skipped: a rerun costs nothing")
        self.assertEqual(len(record.pick(PLAN, 2, have, [], [])), 3, "tier 2 adds its own")
        self.assertEqual(ids(record.pick(PLAN, 1, have, ["upset.it-broke__sad"], [])), ["sentence.upset.it-broke__sad"])
        self.assertEqual(ids(record.pick(PLAN, 1, have, ["win.all-yours"], [])), [], "only, and already recorded")
        self.assertEqual(ids(record.pick(PLAN, 1, have, ["win.all-yours"], ["win.all-yours"])), ["sentence.win.all-yours__happy"],
                         "a retake")

    def test_a_dry_run_prints_and_counts(self):
        out = io.StringIO()
        total = record.dry_run(record.takes(PLAN, 1), out=out)
        self.assertEqual(total, len("[cheerfully] Done! All yours.") + len("[cheerfully] Aw. It broke.") + len("[tiredly] Aw. It broke."))
        self.assertIn("direction: Glum.", out.getvalue())
        self.assertIn(f"3 takes, {total} characters", out.getvalue())

    def test_the_robot_soft_chain(self):
        """provenance.json's chain, as far as it can be checked with no
        original/robot-soft pair in the repo: under its ceilings, no DC
        (the high-pass), the high end cut (the low-pass), the same length."""
        import math
        n = 11025
        x = [0.2 + 0.4 * math.sin(2 * math.pi * 440 * i / n) + 0.2 * math.sin(2 * math.pi * 5000 * i / n) for i in range(n)]
        y = record.robot_soft(x)
        self.assertEqual(len(y), n)
        tail = y[n // 2:]
        rms = math.sqrt(sum(v * v for v in tail) / len(tail))
        self.assertLessEqual(rms, record.RMS_CEILING + 1e-9)
        self.assertLessEqual(max(abs(v) for v in y), record.PEAK_CEILING + 1e-9)
        self.assertLess(abs(sum(tail) / len(tail)), 0.005, "the 150 Hz high-pass takes the offset out")
        def level(hz):
            return abs(sum(v * complex(math.cos(2 * math.pi * hz * i / n), -math.sin(2 * math.pi * hz * i / n)) for i, v in enumerate(tail)))
        self.assertLess(level(5000), level(440) / 4, "the 4.2 kHz low-pass cuts the top")

    def test_the_key(self):
        with tempfile.TemporaryDirectory() as d:
            key = Path(d) / "elevenlabs.key"
            self.assertEqual(record.read_key({"ELEVENLABS_API_KEY": " sk-env\n"}, key), "sk-env", "the environment's first")
            with self.assertRaises(record.KeyError_):
                record.read_key({}, key)
            key.write_text("sk-file\n")
            os.chmod(key, 0o644)
            with self.assertRaises(record.KeyError_) as why:
                record.read_key({}, key)
            self.assertNotIn("sk-file", str(why.exception), "never the key in a message")
            os.chmod(key, 0o600)
            self.assertEqual(record.read_key({}, key), "sk-file")

    def test_a_run_files_each_take_and_a_listening_copy(self):
        """Against a stub: each answer is kept as its master, made 8-bit,
        filed in the manifest (a retake in its old one's place) and copied
        to the listening folder."""
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            bank, archive, listen = root / "bank", root / "archive", root / "listen"
            bank.mkdir()
            (bank / "manifest.json").write_text(json.dumps({"recordings": [{"id": "sentence.upset.it-broke__sad", "old": True}]}))
            sent = []

            class Answer(io.BytesIO):
                def __enter__(self):
                    return self

            def opener(req):
                sent.append(json.loads(req.data)["text"])
                return Answer(b"ID3 mp3 bytes")

            def pcm8(master, target):
                tone(target)
                return {"seconds": 0.6, "samples": [0.3 if (i // 20) % 2 else -0.3 for i in range(6615)]}

            real = record.pcm8
            record.pcm8 = pcm8
            try:
                n = record.record(record.takes(PLAN, 1)[1:], PLAN, "sk-test", archive, bank=bank, opener=opener, listen=listen)
            finally:
                record.pcm8 = real
            self.assertEqual(n, 2)
            self.assertEqual(sent, ["[cheerfully] Aw. It broke.", "[tiredly] Aw. It broke."])
            recs = json.loads((bank / "manifest.json").read_text())["recordings"]
            self.assertEqual([r["id"] for r in recs], ["sentence.upset.it-broke__happy", "sentence.upset.it-broke__sad"])
            self.assertNotIn("old", recs[1])
            self.assertEqual(recs[1]["entryId"], "sentence.upset.it-broke")
            self.assertEqual(recs[1]["delivery"], "G")
            self.assertTrue((archive / "masters" / "sentence.upset.it-broke__sad.mp3").is_file())
            self.assertEqual(sorted(p.name for p in listen.iterdir()), [
                "sentence.upset.it-broke__happy.mp3", "sentence.upset.it-broke__happy.original.wav",
                "sentence.upset.it-broke__happy.robot-soft.wav",
                "sentence.upset.it-broke__sad.mp3", "sentence.upset.it-broke__sad.original.wav",
                "sentence.upset.it-broke__sad.robot-soft.wav"])
            self.assertEqual(sorted(recs[1]["files"]), ["original", "robot-soft"], "voicegen's texture too")
            self.assertEqual(recs[1]["generation"]["seed"], 42)


if __name__ == "__main__":
    unittest.main()
