import AppKit
import BoopKit
import Foundation

/// Boop in a quiet page (`BoardPage`): a board on a frozen clock in the
/// snapshot's state, drawn as a scenario's shot draws it, which must say it
/// shows that state. The bounded wait belongs only to this command, never
/// the runtime.
@MainActor
enum SlimeSnapshots {
    static let timeout: TimeInterval = 15
    /// One page draws them all, as `SlimeStills`' does.
    private static var page: BoardPage?

    /// Runs the app's loop until `done`, or until the bounded wait is over.
    static func wait(until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !done(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    }

    /// The board's whole screen, or, `zoomed`, the slime alone, as a small
    /// tile shows it; or, `free`, on nothing, as the window's scene shows it.
    static func image(_ snapshot: BoardState, to output: URL, zoomed: Bool = false, free: Bool = false) throws -> NSImage {
        var failure: String?, image: NSImage?
        if page == nil {
            var ready = false
            let made = BoardPage(.quiet)
            made.onMessage = { if $0["ready"] != nil { ready = true } else if let why = $0["failed"] as? String { failure = why } }
            wait { ready || failure != nil }
            page = made
        }
        page?.still(snapshot) { result in
            switch result {
            case .failure(let error): failure = error.localizedDescription
            case .success((let picture, let says)):
                if shows(snapshot, says) { image = free ? stage(of: picture) : picture.still(zoomed: zoomed) } else { failure = "Boop doesn't show \(snapshot.jsonLine): it says \(says)" }
            }
        }
        wait { image != nil || failure != nil }
        guard let image, let data = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: data),
              let png = bitmap.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "SlimeSnapshots", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: failure ?? "the page did not draw within \(timeout) seconds"])
        }
        try png.write(to: output)
        print("\(output.lastPathComponent) \(bitmap.pixelsWide)×\(bitmap.pixelsHigh), a quiet board's")
        return image
    }

    /// What the window's live Boop shows of `picture` (`SlimeFaceView.stage`).
    private static func stage(of picture: BoardPage.Picture) -> NSImage? {
        guard let clear = picture.clear(noTopLine: true) else { return nil }
        var crop = SlimeCrop()
        picture.pixels.withUnsafeBytes { crop.follow($0, width: clear.width, height: clear.height, jump: true) }
        let part = SlimeFaceView.stage(of: picture, crop), size = CGSize(width: clear.width, height: clear.height)
        return NSImage(size: CGSize(width: part.width * size.width, height: part.height * size.height), flipped: true) { _ in
            let whole = NSRect(x: -part.minX * size.width, y: -part.minY * size.height, width: size.width, height: size.height)
            NSImage(cgImage: clear, size: size).draw(in: whole, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return true
        }
    }

    /// Whether the board's dbg.state says it shows the snapshot: its base,
    /// act and mood (a mood it doesn't know reads as its startup mood), and
    /// needs you exactly when the snapshot does.
    static func shows(_ snapshot: BoardState, _ state: [String: Any]) -> Bool {
        state["base"] as? String == snapshot.doing && state["act"] as? String == snapshot.activity
            && state["mood"] as? String == snapshot.mood
            && state["screen"] as? String == (snapshot.attn == nil ? "face" : "needs_you")
    }
}
