import Foundation
import NaturalLanguage

/// A sentence as numbers, so two can be compared by meaning. Apple's is
/// on the Mac and free (`AppleVectors`); a better model can take its
/// place behind this.
public protocol LineVectors: Sendable {
    /// Nil for a line it can't read.
    func vector(_ text: String) -> [Double]?
}

/// The Mac's own sentence vectors (NaturalLanguage): nothing leaves the
/// Mac, and nothing is downloaded. Nil where this Mac has none for English.
public final class AppleVectors: LineVectors, @unchecked Sendable {
    private let embedding: NLEmbedding
    private let lock = NSLock()

    public init?() {
        guard let embedding = NLEmbedding.sentenceEmbedding(for: .english) else { return nil }
        self.embedding = embedding
    }

    public func vector(_ text: String) -> [Double]? { lock.withLock { embedding.vector(for: text) } }
}

/// Finds the recorded take nearest in meaning to a line (`NearestRecording`'s
/// first step). It keeps each take's vector once read, so a match costs
/// one vector, the line's.
public final class RecordingMatch: @unchecked Sendable {
    private let vectors: any LineVectors
    private let lock = NSLock()
    /// A take's text, as numbers; nil kept too, so an unreadable one is asked once.
    private var known: [String: [Double]?] = [:]

    public init(_ vectors: any LineVectors) {
        self.vectors = vectors
    }

    private func vector(of text: String) -> [Double]? {
        if let kept = lock.withLock({ known[text] }) { return kept }
        let made = vectors.vector(text.lowercased())
        lock.withLock { known[text] = made }
        return made
    }

    /// Reads each text's vector now, off the caller's queue, so the first
    /// match doesn't wait for them.
    public func warm(_ texts: [String]) {
        let texts = Set(texts)
        DispatchQueue.global(qos: .utility).async { [self] in texts.forEach { _ = vector(of: $0) } }
    }

    /// The take of `among` nearest to `line`, and how near (the cosine of
    /// the two): nil with none readable.
    public func nearest(_ line: String, among: [Recording]) -> (take: Recording, score: Double)? {
        guard let v = vectors.vector(line) else { return nil }
        var best: (take: Recording, score: Double)?
        for take in among {
            guard let t = vector(of: take.text), t.count == v.count else { continue }
            let score = Self.cosine(v, t)
            if score > (best?.score ?? -1) { best = (take, score) }
        }
        return best
    }

    /// How near each of `texts` is to `line`, for those read already
    /// (`warm`): a line never waits for the rest.
    func scores(of texts: Set<String>, to line: String) -> [String: Double] {
        let ready = lock.withLock { known }
        guard texts.contains(where: { ready[$0] != nil }), let v = vector(of: line) else { return [:] }
        return texts.reduce(into: [:]) { out, text in
            if let t = ready[text] ?? nil, t.count == v.count { out[text] = Self.cosine(v, t) }
        }
    }

    static func cosine(_ a: [Double], _ b: [Double]) -> Double {
        var dot = 0.0, x = 0.0, y = 0.0
        for i in a.indices {
            dot += a[i] * b[i]
            x += a[i] * a[i]
            y += b[i] * b[i]
        }
        return x > 0 && y > 0 ? dot / (x.squareRoot() * y.squareRoot()) : 0
    }
}
