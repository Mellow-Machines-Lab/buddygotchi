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
    /// One page draws them all, and one the free ones, as `SlimeStills`' does.
    private static var pages: [Bool: BoardPage] = [:]

    /// Runs the app's loop until `done`, or until the bounded wait is over.
    static func wait(until done: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !done(), Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    }

    /// The board's whole screen, or, `zoomed`, the slime alone, as a small
    /// tile shows it; or, `free`, on nothing, as the window's scene shows it.
    static func image(_ snapshot: BoardState, to output: URL, zoomed: Bool = false, free: Bool = false) throws -> NSImage {
        var failure: String?, image: NSImage?
        if pages[free] == nil {
            var ready = false
            let made = BoardPage(free ? .free : .quiet)
            made.onMessage = { if $0["ready"] != nil { ready = true } else if let why = $0["failed"] as? String { failure = why } }
            wait { ready || failure != nil }
            pages[free] = made
        }
        pages[free]?.still(snapshot) { result in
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
        picture.image.cropping(to: CGRect(origin: .zero, size: SlimeFaceView.stage)).map { NSImage(cgImage: $0, size: SlimeFaceView.stage) }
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
