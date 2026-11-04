#if DEBUG
    import CoreGraphics
    import Foundation
    import Synchronization

    /// One gate's answer in `build/probes/<name>.json` (SPEC-FURL-2026-11-03-003 R2).
    struct ProbeResult {
        enum Verdict: String {
            case yes, no, partial, error
        }

        let name: String
        var verdict: Verdict
        var reason: String
        /// Plain JSON values: numbers, strings, booleans, arrays and dictionaries of them.
        var measurements: [String: Any] = [:]

        /// Writes the result as sorted JSON; the folder is the run's, created by `NookBarProbes`.
        func write(into folder: URL) throws {
            let document: [String: Any] = [
                "gate": name,
                "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
                "measuredAt": ISO8601DateFormatter().string(from: Date()),
                "verdict": verdict.rawValue,
                "reason": reason,
                "measurements": measurements,
            ]
            let data = try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: folder.appending(path: name + ".json"), options: .atomic)
        }
    }

    /// The lines that arrive on a file handle, for the helper's stdin and the helper's replies on stdout.
    nonisolated final class LineStream: Sendable {
        let lines: AsyncStream<String>
        private let continuation: AsyncStream<String>.Continuation
        private let pending = Mutex(Data())

        init(reading handle: FileHandle) {
            (lines, continuation) = AsyncStream.makeStream(of: String.self)
            handle.readabilityHandler = { [self] handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else {
                    handle.readabilityHandler = nil
                    continuation.finish()
                    return
                }
                let complete = pending.withLock { data -> [String] in
                    data.append(chunk)
                    var lines: [String] = []
                    while let newline = data.firstIndex(of: 0x0A) {
                        lines.append(String(decoding: data[data.startIndex..<newline], as: UTF8.self))
                        data.removeSubrange(data.startIndex...newline)
                    }
                    return lines
                }
                for line in complete { continuation.yield(line) }
            }
        }
    }

    /// The plain values that result files hold for times, points and frames.
    nonisolated enum ProbeValues {
        static func milliseconds(from start: Date, to end: Date) -> Double {
            (end.timeIntervalSince(start) * 10_000).rounded() / 10
        }

        static func point(_ point: CGPoint) -> [Double] { [Double(point.x), Double(point.y)] }

        static func rectangle(_ frame: CGRect) -> [Double] {
            [Double(frame.minX), Double(frame.minY), Double(frame.width), Double(frame.height)]
        }
    }

    /// JSON lines between the probe and its helper process.
    enum ProbeJSON {
        static func line(_ object: [String: Any]) -> String {
            let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data("{}".utf8)
            return String(decoding: data, as: UTF8.self)
        }

        static func object(_ line: String) -> [String: Any]? {
            (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any]
        }
    }
#endif
