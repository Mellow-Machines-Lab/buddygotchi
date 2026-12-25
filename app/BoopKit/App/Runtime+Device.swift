import Foundation
import LinkKit
import MellowHarness

// The device: its link coming and going, its messages and events, and
// what the rules and the brain send it. On `home`, but `reconnectDevice`.
extension Runtime {
    /// The transport connected or dropped. On a drop the link fails every
    /// reaction still waiting for its `ended`, which HISTORY then says
    /// didn't happen, since that may never come. The
    /// device plays on, though, and the link may be back a second later,
    /// so a tap on a finish still playing still opens its thread.
    func connection(_ up: Bool) {
        let now = options.clock()
        rig.touch = nil  // a board that comes back plays none of the old ones
        rig.link.connection(up, now: now)
        showBlobs.forget()
        pipeline.link(up: up, at: now)
        if !up { run(core.linkDown(at: now)) }
        changed()
    }

    /// A message from the device: its `hello`, answered by the link with the
    /// latest `state`; an `ev` (`deviceEvent`); how a `do` ended, which
    /// the link hands to whoever asked for it, and which is logged here.
    func device(_ line: String) {
        let now = options.clock()
        switch rig.link.receive(line, now: now) {
        case .ended(let ended):
            options.log("device: do \(ended.id) ended \(ended.how.rawValue)" + (ended.why.map { " (\($0))" } ?? ""))
            emit(DebugLog.ended(ended, at: now))
        default:
            break
        }
        changed()
    }

    /// The first board that fits and is tapped over Bluetooth, on
    /// onboarding's pairing tap or any later, is the one Boop takes from
    /// then on (`AppSettings.board`): saying hello isn't enough, since any
    /// board in range does.
    func remember() {
        guard settings.board == nil, rig.transport?.name == "ble", let hello = rig.link.hello else { return }
        saveSettings { $0.board = hello.id }
        options.log("device: remembering \(hello.id); Boop takes only it over Bluetooth until Settings forgets it")
        options.chooseBoard?(BoopDevice.advertised(hello.id))
        changed()
    }

    /// Your mouse on Boop in the Mac's own window, as that Boop said what
    /// it felt: a tap, a gesture, or the touch an invite asked for. It has
    /// reacted already, and counts as a touch on the board does, once; a
    /// board on the link reacts too (`touch` in its `state`), since the two
    /// are one Boop.
    public func touchedInWindow(_ line: String) {
        home.async { [weak self] in
            guard let self, case .event(let ev) = Wire.decode(line), ["tap", "gesture", "invite"].contains(ev.kind) else { return }
            if rig.link.connected, let latest = rig.latest, let as_ = ev.kind == "gesture" ? ev.did : ev.kind, as_ != Core.dismissGesture {
                rig.touches += 1
                rig.touch = ["n": .int(rig.touches), "as": .string(as_)]
                if ev.kind == "invite" { rig.touch?["touch"] = ev.data["touch"] }
                show(latest)
            }
            deviceEvent(ev, inWindow: true)
            changed()
        }
    }

    /// A tap, or BOOT's push-to-talk, on the board, or how an ask or an
    /// invite ended. `inWindow`: a touch on the Mac's own window instead,
    /// which says nothing of the board: not which one is yours, nor where
    /// it sits.
    func deviceEvent(_ ev: DeviceEvent, inWindow: Bool = false) {
        let now = options.clock()
        // A demo played for a camera waits for your own finger: a tap, a
        // gesture, an answer, or the touch an invite asked for.
        if let felt = demoFelt, !inWindow {
            let yours = switch ev.kind {
            case "tap", "gesture": true
            case "invite": ev.did.flatMap(Moment.Invite.End.init(rawValue:))?.isYours == true
            default: false
            }
            if yours { home.async { felt() } }
        }
        switch ev.kind {
        case "tap":
            let finish = BoopDevice.finish(tapped: ev), button = BoopDevice.button(tapped: ev)
            if !inWindow { onBoardTap?(button) }
            options.log((inWindow ? "window" : "device") + ": tap" + (ev.did.map { " (\($0))" } ?? "") + (finish.map { " on do \($0)" } ?? "")
                + (BoopDevice.was(tapped: ev).map { " was \($0)" } ?? ""))
            let opens = finish.flatMap { rig.reactions.opens(finish: $0) }
            if inWindow { return run(pipeline.poke(at: now, finish: opens)) }
            remember()
            // Onboarding hears every tap and BOOT press, which it was, and
            // whether it was on a finish, after the core takes it (onTap
            // is called on `home`, after this returns).
            home.async { [weak self] in self?.onTap?(button, opens != nil) }
            // BOOT: the core decides whether it hands you the next agent;
            // the board has played its guess (its hand-off, or a poke).
            if button { return run(pipeline.press(at: now, finish: opens)) }
            // Waiting to be shown where it sits: this tap is that, not a poke.
            if placing != nil { return placeHere(at: now) }
            // A poke. The device has already poked,
            // cutting the animation playing but not a reaction's `say` or face;
            // on the brain's finish that names whose turn it was it only
            // dipped, and the tap opens that thread.
            run(pipeline.poke(at: now, finish: opens))
        case "gesture":
            options.log((inWindow ? "window" : "device") + ": gesture \(ev.did ?? "?")")
            if let kind = ev.did, !inWindow { onBoardGesture?(kind) }
            // Waiting to be shown where it sits: a touch on its face is that.
            if let kind = ev.did, !inWindow, places(gesture: kind) { return placeHere(at: now) }
            // A tap on its nose or its belly is a tap to onboarding too:
            // the middle of the screen is where most people tap it first.
            if !inWindow, ev.did.flatMap(Touch.read)?.touch == .poke { home.async { [weak self] in self?.onTap?(false, false) } }
            if let kind = ev.did { run(pipeline.gesture(kind, request: BoopDevice.request(held: ev), at: now)) }
        case "drawer":
            // The agents' drawer, the board's own: open (from the row it
            // has scrolled to), shut, or a row picked in it, by its number.
            options.log("device: drawer \(ev.did ?? "?")" + (BoopDevice.row(picked: ev).map { " \($0)" } ?? ""))
            // Onboarding's tour hears it open, and a row picked.
            if let did = ev.did, did != "closed" { home.async { [weak self] in self?.onDrawer?(did) } }
            switch ev.did {
            case "open", "closed":
                run(pipeline.drawer(open: ev.did == "open", from: BoopDevice.rows(from: ev), at: now))
            case "pick": if let row = BoopDevice.row(picked: ev) { run(pipeline.pick(row: row, at: now)) }
            default: break
            }
        case "card":
            // The card Boop holds: swiped to the next or the one before,
            // tapped, which opens it on the Mac, or put away.
            options.log("device: card \(ev.did ?? "?")")
            switch ev.did {
            case "next": run(pipeline.swipeCard(by: 1, at: now))
            case "prev": run(pipeline.swipeCard(by: -1, at: now))
            case "open": run(pipeline.tapCard(at: now))
            case "close": run(pipeline.closeCard(at: now))
            default: break
            }
        case "agent":
            // A swipe across the bar: the next agent or the one before; a
            // tap on one in the row or the list: that one, by its number;
            // a tap on the top line: the watched one's thread opens on the
            // Mac, as a row picked in the drawer did.
            let id = BoopDevice.row(picked: ev)
            options.log("device: agent \(ev.did ?? "?")" + (id.map { " \($0)" } ?? ""))
            switch ev.did {
            case "next": run(pipeline.swipeAgent(by: 1, at: now))
            case "prev": run(pipeline.swipeAgent(by: -1, at: now))
            case "watch": if let id { run(pipeline.watchAgent(id: id, at: now)) }
            case "open":
                guard let id else { break }
                // Onboarding's tour hears a thread opened from the board.
                if core.rows.values.contains(id) { home.async { [weak self] in self?.onDrawer?("pick") } }
                run(pipeline.pick(row: id, at: now))
            default: break
            }
        case "invite":
            // An invite's end, which the board decides; its touch is the
            // invite's, never a tap or a gesture as well.
            guard let end = ev.did.flatMap(Moment.Invite.End.init(rawValue:)), let skit = ev.data["skit"]?.string else { break }
            guard rig.reactions.isAsked(skit: skit, touch: ev.data["touch"]?.string) else {
                options.log("device: invite \(skit) \(end.rawValue), not the invite asked: dropped")
                break
            }
            guard let step = pipeline.invite(end, skit: skit, touch: ev.data["touch"]?.string, ms: ev.data["ms"]?.int, at: now) else {
                options.log("device: invite \(skit) \(end.rawValue), and it had ended: dropped")
                break
            }
            options.log("device: invite \(skit) \(end.rawValue)")
            run(step)
            if let e = harness.log.events.last(where: { $0.type == .invite }), e.at == now { writerInviteEnded(e) }
        case "talk_on", "talk_off":
            options.log("device: \(ev.kind)")
            // The device already shows `listening`.
            run(core.listen(ev.kind == "talk_on", by: .device, at: now))
        default:
            break
        }
    }

    /// A snapshot for `rig`'s device.
    func show(_ snapshot: BoardState) {
        rig.latest = snapshot
        let now = options.clock()
        var fields = showBlobs.fields(snapshot.fields, show: snapshot.show == nil ? nil : core.boardShow(at: now), link: rig.link,
                                      now: now) { [core] up in
            up.show.scene.map { SceneArt.script($0, turn: up.id, pack: core.config.pack) } ?? ShowPicture.bytes(up.show)
        }
        if let touch = rig.touch { fields["touch"] = .object(touch) }
        rig.link.update(state: fields, now: now)
    }

    /// A word of the work stream that comes forward: it waits in the
    /// device's queue for up to `BoopDevice.callTTL`, and a board that
    /// doesn't play the stream refuses it.
    func playCall(_ args: JSONObject) {
        rig.link.do(WorkStream.action, args: args, play: .next, ttl: BoopDevice.callTTL, by: .rule, now: options.clock()) { _ in }
    }

    /// Drops the device links and looks for the devices again now.
    public func reconnectDevice() {
        rig.link.transport?.reconnect()
    }
}


// The Mac's speech on the board's speaker (`BoardSound`).
extension Runtime {
    /// Where `SoundPlayer` sends a line's sound: the board on the link, when
    /// it plays speech, asked and sent on `home`.
    func boardVoice() -> SoundPlayer.Board {
        let home = self.home
        return SoundPlayer.Board(
            ready: { [weak self] in
                await withCheckedContinuation { done in
                    home.async { done.resume(returning: self.map { BoardSound.takes($0.rig.link) } ?? false) }
                }
            },
            send: { [weak self] samples in
                await withCheckedContinuation { done in
                    home.async { done.resume(returning: self?.speakOnBoard(samples) ?? false) }
                }
            })
    }

    /// Sends a line's sound to the board: true once it's going. On `home`.
    func speakOnBoard(_ samples: [Int16], fast: Bool = false) -> Bool {
        guard BoardSound.send(samples, on: rig.link, fast: fast, now: options.clock()) != nil else { return false }
        pumpStream()
        return true
    }

    /// While a stream goes, its parts are sent every 20 ms, as the link
    /// takes them; the timer stops once the last has gone. On `home`.
    func pumpStream() {
        guard streamTimer == nil, rig.link.streaming != nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: home)
        timer.schedule(deadline: .now() + .milliseconds(20), repeating: .milliseconds(20), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            rig.link.pump(now: options.clock())
            if rig.link.streaming == nil {
                streamTimer?.cancel()
                streamTimer = nil
            }
        }
        streamTimer = timer
        timer.resume()
    }

    /// The link's speed for speech, with no speech service: `seconds` of a
    /// test sound to the board as fast as the link takes it (`{"dev":
    /// "audio_test"}`). The board's report is boop.log's `audio:` line.
    func audioTest(seconds: Double, who: String = "dev") {
        let seconds = max(0.5, min(seconds, 8))
        guard BoardSound.takes(rig.link) else {
            return options.log("\(who): audio test: no board on the link that plays speech")
        }
        let sent = speakOnBoard(BoardSound.testTone(seconds: seconds), fast: true)
        options.log("\(who): audio test: \(String(format: "%.1f", seconds)) s of test sound " + (sent ? "going to the board" : "not sent"))
    }
}
