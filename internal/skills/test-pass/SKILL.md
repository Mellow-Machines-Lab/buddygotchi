---
name: test-pass
description: Run Boop's agent test pass from internal/TESTPASS.md — the long nightly regression run over the simulator, the board and the Mac app, or a few of its cases for one change. Use only when the owner asks for it: "do an agent test pass", "run the test pass", "run the nightly", "/test-pass". Never start the full run on your own while making a change.
---

# Boop's test pass

[internal/TESTPASS.md](../../TESTPASS.md) is the whole procedure; this
file says only how much of it to run.

1. **Which run.** "A test pass", "the nightly" or a length of time ("for
   the night", "24 hours") is the full run: every pass, A to N, looped
   (its §5). Anything narrower ("test the asks", "check my change") is
   the few cases §5's table picks, once. When it isn't clear, run the
   few cases and say the full run is there to ask for.
2. **Before a full run**, say what it will hold and for about how long:
   the board (`internal/tools/boopctl board`), and whether `BOOP_JEV_KEY`
   is set, since the cases marked (key) spend Jev requests.
3. **Run it** by TESTPASS.md §1 to §4, writing each result as §3 says.
   Fix nothing unless the owner asked for fixes too.
4. **Report** as §3's end says, and leave the rigs as §5's last line says.
