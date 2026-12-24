"""Trains the nets on judged scenes and scores them on hidden ones.

What a net earns is the judge's own score, 0 to 10, for what Boop would do by
it: the mean over scenes, and how often it does something judged wrong (3 or
under). `best` is the most anyone could earn there.
"""
import json, re
import torch
import nets as N

HOW = 1.0  # how sharp the judged scores are as a target: a point is e times likelier


def load(scenes, labels):
    s, l = [json.loads(x) for x in open(scenes)], {}
    for x in open(labels):
        x = json.loads(x)
        l[x["id"]] = x
    s = [x for x in s if x["id"] in l]
    return s, l


def loss(out, b, feel=2.0):
    total = feel * ((out["feel"] - b["feel"]) ** 2).mean() * 10
    for q in N.HEADS:
        mask = b[q + "_mask"]
        some = mask.any(1)
        if not some.any():
            continue
        want = (b[q] / HOW).masked_fill(~mask, -1e9)[some].softmax(1)
        got = N.logits(out, b, q)[some].log_softmax(1)
        total = total - (b["rare"][some] * (want * got.masked_fill(~mask[some], 0)).sum(1)).mean()
    # Offer or ask, where the judge would do either.
    does = b["how"] > 0
    if does.any():
        v = N.logits(out, b, "ask")[does]
        over = v[:, :-1].max(1)[0] - v[:, -1] - out["over"][does, 1]
        total = total + nn_bce(over, (b["how"][does] == 2).float())
    return total


nn_bce = torch.nn.functional.binary_cross_entropy_with_logits


@torch.no_grad()
def score(net, b, old=False):
    """Each head's mean judged score, its share judged wrong, and the feelings' error."""
    net.eval()
    out = net(b)
    r = {}
    for q in N.HEADS:
        mask = b[q + "_mask"].clone()
        if old and q == "whim":
            for w in N.D.NEW_WHIMS:
                mask[:, N.WHIMS.index(w)] = False
        some = mask.sum(1) > 1
        if not some.any():
            continue
        bb = dict(b)
        bb[q + "_mask"] = mask
        p, y = N.choices(out, bb, q)[some], b[q][some].masked_fill(~mask[some], 0)
        best = y.max(1)[0]
        r[q] = dict(n=int(some.sum()), got=(p * y).sum(1).mean().item(), best=best.mean().item(),
                    wrong=(p * ((y <= 3) & (best[:, None] > 4))).sum(1).mean().item(),
                    chance=((y * mask[some]).sum(1) / mask[some].sum(1)).mean().item())
    r["feel"] = dict(n=len(b["x"]), off=(out["feel"] - b["feel"]).abs().mean().item() * 10)
    return r


def total(r):
    """One number: how much of what could be earned over chance was, a head an equal share."""
    qs = [q for q in ("face", "ask", "whim", "say") if q in r]
    weight = dict(face=1, ask=1, whim=1, say=0.25)
    return sum(weight[q] * (r[q]["got"] - r[q]["chance"]) / max(.1, r[q]["best"] - r[q]["chance"]) for q in qs) / sum(weight[q] for q in qs)


def show(name, r):
    print(f"{name:22s} {total(r) * 100:5.1f} | " + "  ".join(
        f"{q} {v['got']:.2f}/{v['best']:.2f} wrong {v['wrong'] * 100:.0f}%" for q, v in r.items() if q != "feel") + f" | feel off {r['feel']['off']:.2f}",
        flush=True)


def train(net, data, dev, epochs, lr, size=128, near=0.0, decay=1e-2, seed=0, said=None):
    torch.manual_seed(seed)
    opt = torch.optim.AdamW([p for p in net.parameters() if p.requires_grad], lr=lr, weight_decay=decay)
    steps = epochs * (len(data["x"]) // size + 1)
    plan = torch.optim.lr_scheduler.OneCycleLR(opt, lr, total_steps=steps, pct_start=0.1)
    best, kept = -9, None
    for e in range(epochs):
        net.train()
        order = torch.randperm(len(data["x"]))
        for i in range(0, len(order), size):
            b = N.take(data, order[i:i + size])
            l = loss(net(b), b)
            if near:
                l = l + near * net.drift()
            opt.zero_grad()
            l.backward()
            torch.nn.utils.clip_grad_norm_(net.parameters(), 1.0)
            opt.step()
            if hasattr(net, "held"):
                net.held()
            plan.step()
        if e % 3 == 2 or e == epochs - 1:
            t = total(score(net, dev))
            if t > best:
                best, kept = t, {k: v.clone() for k, v in net.state_dict().items()}
            if said and e % said == said - 1:
                print(f"  epoch {e + 1}: loss {l.item():.3f}, dev {t * 100:.1f}", flush=True)
    net.load_state_dict(kept)
    return best


# The app's; and a bigger net that reads events in order, trained beside it now
# and then to see whether a bigger one would earn more. It didn't.
MAKE = dict(rows=N.Rows, gru=lambda: N.Trained(16, 24))
# epochs, step size, and the pull back to where the numbers began
PLAN = dict(rows=(24, 0.01, 1e-3), gru=(60, 5e-3, 0))


def run(name, data, dev, seed, epochs=None, said=None, near=None):
    torch.manual_seed(seed)
    net = MAKE[name]()
    e, lr, pull = PLAN[name]
    near = pull if near is None else near
    train(net, data, dev, epochs or e, lr, near=near, decay=0 if near else 3e-2, seed=seed, said=said)
    if hasattr(net, "prune"):
        net.prune()
        train(net, data, dev, 8, lr / 3, near=near, decay=0, seed=seed)
    return net


def write(net, path):
    """The app's table (`FeelingsNet`)."""
    # A row a line, so a change reads as one.
    text = json.dumps(net.table(), indent=1)
    text = re.sub(r"\{\s*([^{}]*?)\s*\}", lambda m: "{ " + re.sub(r"\s*\n\s*", " ", m[1]) + " }", text)
    path.write_text(text + "\n")


def examples(net, scenes, path):
    """Moments and their scores, for the app's test (`FeelingsNetTests`)."""
    # The numbers as written, so the app's test reads what ships.
    net = net.rounded()
    few = scenes[:: max(1, len(scenes) // 40)]
    b = N.batch(few)
    with torch.no_grad():
        out = net(b)
    out["ask"][:, -1] += out["over"][:, 0]  # asking nothing has the bar in its row, as in the table
    with open(path, "w") as f:
        for i, s in enumerate(few):
            keys = ("id", "tokens", "now", "minute", "untouched", "since_touched", "here", "closeness", "temperament", "mood", "level")
            f.write(json.dumps({**{k: s[k] for k in keys}, "feel": {n: round(v, 4) for n, v in zip(N.FEELS, out["feel"][i].tolist())},
                                "moment": {m: round(v, 4) for m, v in zip(N.T.MOMENTS, b["x"][i].tolist()) if v},
                                "scores": {q: {o: round(out[q][i, HEAD.index(o)].item() * N.TOSS
                                                           - (net.w["face_first"].item() if q == "face" and o == opts[0] else 0), 4) for o in opts}
                                           for q, opts in s["options"].items() for HEAD in [N.HEADS[q]]}}) + "\n")
