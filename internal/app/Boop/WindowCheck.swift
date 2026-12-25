import AppKit
import BoopKit
import SwiftUI

/// `Boop --window-check [--pictures DIR]`: the live Boop in the app's own
/// window, as the window server draws it, in a real window off every
/// screen, then exits. The snapshots draw a still in its place, so only
/// this sees what a live view does with the board's picture. No runtime, no
/// Bluetooth, no sound.
@MainActor
enum WindowCheck {
    static func run(pictures: URL?) -> Never {
        guard SlimeFeed.canShow else { fail("window: this build has no Boop to show; it needs Emscripten (app/tools/simulator.sh)") }
        setlinebuf(stdout)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("boop-window-check-\(getpid())")
        defer { try? FileManager.default.removeItem(at: home) }
        let model = Snapshots.model(.boop(home: home, hookPath: home.appendingPathComponent("agent-hook").path), status: nil)
        model.status = Snapshots.status(sessions: [["claude", "jetpack", "work"]])
        model.shown = true
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: Theme.width, height: Theme.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: PopoverView(model: model, height: Theme.height))
        window.orderFrontRegardless()
        if let pictures { try? FileManager.default.createDirectory(at: pictures, withIntermediateDirectories: true) }

        for (name, line) in poses {
            model.slime.send(line)
            pause(2.2)
            guard let picture = shot(window), let crown = crown(picture) else { fail("window: no Boop in the window's picture") }
            // Its foot is on its light, so its head is well under the buttons.
            guard (60...90).contains(crown) || name == "working" else { fail("window: \(name), Boop's head is at \(crown) pt, not under the header") }
            if let pictures { save(picture, pictures.appendingPathComponent("\(name).png")) }
        }
        print("window: ok")
        exit(0)
    }

    private static func state(_ rest: String) -> String { #"{"t":"state","vol":0,"mood":"calm",\#(rest)}"# }
    private static let poses = [
        ("idle", state(#""base":"idle","busy":0"#)),
        ("working", state(#""base":"working","act":"terminal","busy":1"#)),
        ("typing", state(#""base":"idle","busy":0,"when":["typing"]"#)),
        ("asleep", state(#""base":"asleep","busy":0"#)),
    ]

    static func pause(_ seconds: TimeInterval) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }

    /// The window as the window server has it, live layers and all: its own
    /// process may take that with no permission.
    private static func shot(_ window: NSWindow) -> CGImage? {
        typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        return unsafeBitCast(symbol, to: Take.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?.takeRetainedValue()
    }

    /// How far down the window Boop's head is, at its middle.
    private static func crown(_ image: CGImage) -> CGFloat? {
        let bitmap = NSBitmapImageRep(cgImage: image), scale = CGFloat(image.width) / Theme.width
        return (0..<Int(180 * scale)).first { y in
            (bitmap.colorAt(x: image.width / 2, y: y)?.usingColorSpace(.sRGB)?.blueComponent ?? 0) > 0.5
        }.map { CGFloat($0) / scale }
    }

    private static func save(_ image: CGImage, _ url: URL) {
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
