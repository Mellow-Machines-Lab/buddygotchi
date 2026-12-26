import Accelerate
import AppKit
import BoopKit
import IOSurface
import WebKit

/// A board running in a page of the app's (simulator/README.md): the
/// firmware as WebAssembly, the one copy the app carries. Boop's body on
/// the screen is one (`BoardWindow`), and Boop in the app's own windows is
/// another only while it has no body there (`SlimeFeed`). Any window can
/// show a page's Boop: its picture comes out frame by frame while it's
/// shared (`simulator/web/live.js`).
///
/// The page's files come from the app's Resources, or from beside `make
/// dev`'s debug binary, served by a scheme of its own, since a page from a
/// file may not fetch its WebAssembly. It reaches nothing else.
@MainActor
final class BoardPage: NSObject, WKScriptMessageHandler, WKURLSchemeHandler, WKNavigationDelegate {
    enum Kind {
        /// Boop's body on the screen: heard, touched and plugged into the app.
        case body
        /// Boop with no body: silent, and off every screen.
        case quiet
        /// The same with Boop and what it's at alone: no words, no agents.
        /// With no board, it's Boop's body, and heard (`SlimeFeed.plug`).
        case free

        var page: String { self == .body ? "desk.html" : "quiet.html" }
        var address: String { self == .free ? page + "?free" : page }
    }

    /// The board's screen as it last drew it.
    struct Picture {
        /// Boop cut free of the glass (`cutFree` in simulator/web/live.js),
        /// or, of a `quiet` board or with more than Boop on it, the whole
        /// screen. On black the two are the same.
        let image: CGImage
        /// Its bytes: RGBA, row by row, colours multiplied by their alpha.
        let pixels: Data
        /// The same for a layer to show as it is, when there was one free: a
        /// layer converts a `CGImage` to the screen's colours itself, on the
        /// main thread, 2 ms each.
        let surface: IOSurface?
        /// Boop is all there is on it: no card in its hands, no list over it.
        let alone: Bool
    }

    /// The pages' folder, if the build has one.
    nonisolated static let folder: URL? = {
        guard let folder = Bundle.main.url(forResource: "simulator", withExtension: nil),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent(Kind.body.page).path) else { return nil }
        return folder
    }()
    private static let scheme = "boop-board"

    let kind: Kind
    /// Nil once it's closed.
    private(set) var webView: WKWebView?
    /// What the page says, but for its pictures.
    var onMessage: ([String: Any]) -> Void = { _ in }
    /// Each picture of its board, while it's shared.
    var onPicture: ((Picture) -> Void)?
    /// WebKit ended the page's process, and its board with it: it's being
    /// loaded again.
    var onLost: () -> Void = {}
    /// A page WebKit thinks nobody sees runs at a few frames a second, so
    /// a quiet one has a window of its own, off every screen.
    private var window: NSWindow?

    init(_ kind: Kind) {
        self.kind = kind
        super.init()
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        // Boop's speaker needs no click first; onboarding's board has none.
        config.mediaTypesRequiringUserActionForPlayback = kind == .quiet ? .all : []
        config.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        config.userContentController.add(self, name: "board")
        let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 2, height: 2), configuration: config)
        web.navigationDelegate = self
        // Clear, as the board's picture is in its panel's round corners: the glass shows there.
        web.setValue(false, forKey: "drawsBackground")
        webView = web
        if kind != .body {
            let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 2, height: 2), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.ignoresMouseEvents = true
            window.isExcludedFromWindowsMenu = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            window.contentView = web
            self.window = window
            keepPace(true)
            window.orderBack(nil)
        }
        load()
    }

    /// Stops the page and its board for good.
    func close() {
        onPicture = nil
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "board")
        webView?.removeFromSuperview()
        webView = nil
        window?.close()
        window = nil
    }

    /// Runs a line of the page's script.
    func run(_ script: String, _ arguments: [String: Any] = [:], then: ((Result<Any, Error>) -> Void)? = nil) {
        webView?.callAsyncJavaScript(script, arguments: arguments, in: nil, in: .page) { then?($0) }
    }

    /// Hands out the body's pictures, or stops: the one it has now at once,
    /// then each it draws. They cost nothing while nobody asks.
    func share(_ on: Bool) {
        keepPace(on)
        run("window.share(on)", ["on": on])
    }

    /// The page draws at its board's pace even when another window covers
    /// all of it, as the app's own open window can: WebKit would slow it to
    /// a few frames a second. Where WebKit has no such switch, it slows.
    private func keepPace(_ on: Bool) {
        guard let webView, webView.responds(to: NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")) else { return }
        webView.setValue(!on, forKey: "windowOcclusionDetectionEnabled")
    }

    private func load() {
        guard let webView, let url = URL(string: "\(Self.scheme)://board/\(kind.address)") else { return }
        webView.load(URLRequest(url: url))
    }

    // MARK: What comes out of it

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.webView === webView, let body = message.body as? [String: Any] else { return }
        onMessage(body)
    }

    /// A picture, as the page posts it: its bytes, and "width height alone".
    private func picture(_ request: URLRequest) -> Picture? {
        let about = (request.value(forHTTPHeaderField: "X-Frame") ?? "").split(separator: " ").compactMap { Int($0) }
        guard about.count == 3, let pixels = request.httpBody, (1...4096).contains(about[0]), (1...4096).contains(about[1]),
              pixels.count == about[0] * about[1] * 4,
              let image = CGImage.rgba(pixels, width: about[0], height: about[1]) else { return nil }
        return Picture(image: image, pixels: pixels, surface: surface(pixels, about[0], about[1]), alone: about[2] != 0)
    }

    /// The surfaces pictures are shown from, each used again once nothing
    /// shows it any more.
    private var surfaces: [IOSurface] = []
    private static let mostSurfaces = 5

    private func surface(_ pixels: Data, _ width: Int, _ height: Int) -> IOSurface? {
        surfaces.removeAll { $0.width != width || $0.height != height }
        var free = surfaces.first { !$0.isInUse }
        if free == nil, surfaces.count < Self.mostSurfaces,
           let new = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: kCVPixelFormatType_32BGRA]) {
            if let space = CGColorSpace(name: CGColorSpace.sRGB)?.copyPropertyList() { IOSurfaceSetValue(new, kIOSurfaceColorSpace, space) }
            surfaces.append(new)
            free = new
        }
        guard let free, free.lock(options: [], seed: nil) == KERN_SUCCESS else { return nil }
        defer { free.unlock(options: [], seed: nil) }
        return pixels.withUnsafeBytes { from in
            var rgba = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: from.baseAddress!), height: vImagePixelCount(height),
                                     width: vImagePixelCount(width), rowBytes: width * 4)
            var bgra = vImage_Buffer(data: free.baseAddress, height: vImagePixelCount(height), width: vImagePixelCount(width), rowBytes: free.bytesPerRow)
            return vImagePermuteChannels_ARGB8888(&rgba, &bgra, [2, 1, 0, 3], vImage_Flags(kvImageNoFlags)) == kvImageNoError ? free : nil
        }
    }

    // MARK: The page

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === self.webView else { return }
        onLost()
        load()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == Self.scheme ? .allow : .cancel)
    }

    /// Its pictures come in, and its files go out, from its folder and nowhere else.
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let folder = Self.folder, let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        if url.path == "/frame" {
            if let picture = picture(task.request) { onPicture?(picture) }
            return answer(task, url, status: 204, type: "text/plain", Data())
        }
        let file = folder.appendingPathComponent(url.path).standardizedFileURL
        guard file.path.hasPrefix(folder.standardizedFileURL.path + "/"), let data = try? Data(contentsOf: file) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        let type = switch file.pathExtension {
        case "html": "text/html; charset=utf-8"
        case "js": "text/javascript"
        case "wasm": "application/wasm"
        case "png": "image/png"
        default: "application/octet-stream"
        }
        answer(task, url, status: 200, type: type, data)
    }

    private func answer(_ task: WKURLSchemeTask, _ url: URL, status: Int, type: String, _ data: Data) {
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": type, "Content-Length": String(data.count)])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
