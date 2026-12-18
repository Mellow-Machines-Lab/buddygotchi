import Foundation
import LinkKit

extension Runtime {
    /// Manual samples on the Mac body. These are ordinary board commands,
    /// without a pretend chat, an invite or a recorded user interaction.
    public enum ReactionPreview: Int, CaseIterable, Sendable {
        case welcome, thanks, finish

        public var title: String {
            switch self {
            case .welcome: "Welcome back"
            case .thanks: "Acknowledgement"
            case .finish: "Task complete"
            }
        }

        func moment(at index: Int, in pack: CharacterPack, address: AddressTitle? = nil) -> Moment? {
            let samples: [(String?, String)]
            switch self {
            case .welcome:
                samples = [("greet-peek", "sentence.back.already"), ("greet-bob", "sentence.back.there-you-are"),
                           ("greet-sway", "sentence.back.youre-back"), ("greet-bound", "sentence.back.early"),
                           ("greet-spin", "sentence.back.days"), ("greet-reach", "sentence.back.missed-you")]
            case .thanks:
                samples = [("ack-nod", "word.talk-thanks.thanks"), ("ack-bow", "nonverbal.talk-yes.mhm"),
                           ("ack-glow", "nonverbal.talk-thanks.aww"), ("ack-bounce", "sentence.needs.quick-thanks")]
            case .finish:
                samples = [(nil, "sentence.win.all-yours"), (nil, "sentence.win.ta-da"),
                           (nil, "sentence.win.nice-one"), (nil, "sentence.win.wrap")]
            }
            let (clip, id) = samples[index % samples.count]
            let take: Take?
            if let address {
                let purpose: Voice.AddressMoment = switch self {
                case .welcome: .welcome
                case .thanks: .thanks
                case .finish: .finish
                }
                take = Voice.address(address, at: purpose, face: "happy", in: pack)
            } else {
                take = Take.all(in: pack).first { $0.id == id + "__happy" && $0.moods.contains("happy") }
            }
            guard let take else { return nil }
            var moment = Moment(anim: self == .finish ? "task_complete" : nil, say: .init(takes: [take]),
                                mood: "happy", loops: 1, outcome: self == .finish ? "success" : nil)
            moment.clip = clip
            return moment
        }
    }

    public func previewReaction(_ kind: ReactionPreview, addressed: Bool = false) {
        home.async { [weak self] in
            guard let self, rig.transport?.name == "simulator", rig.link.connected,
                  let state = rig.latest, state.attn == nil, state.list == nil, state.doing != "asleep",
                  !state.onCall, !state.speaking, core.reactionBlock == nil, !rig.reactions.holdsTouch,
                  reactionPreviewID == nil else { return }
            let now = options.clock(), index = previewCounts[kind] ?? 0
            let title = addressed ? settings.addressTitle : nil
            guard !addressed || (title != nil && state.vol > 0 && core.listening == nil && rig.link.hello.map({ DeviceInfo($0).hasTheVoice }) == true),
                  core.talk(talk, at: now) != .quiet, let item = kind.moment(at: index, in: buddy.pack, address: title) else { return }
            doSent()
            let id = rig.link.do(item.name, args: item.args, play: .ifFree, ttl: BoopDevice.reactionTTL,
                                 by: .rule, now: now) { [weak self] outcome in
                guard let self else { return }
                doEnded()
                if case .ended(let end) = outcome, end.how != .skipped {
                    previewCounts[kind] = index + 1
                }
                reactionPreviewID = nil
                updateCrew(at: options.clock())
            }
            if let id {
                reactionPreviewID = id
                updateCrew(at: now)
            }
        }
    }
}
