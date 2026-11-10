import Foundation
import Testing

/// Where the style reaches macOS (slice 11, INV4, INV5): the desktop picture and its decoding sit in the sampler, the
/// window list's menu level in `MenuBarWindows`, and no file of the style writes a preference or logs.
@Suite("Style boundaries")
struct StyleBoundaryTests {
    static let sampler = "NookBarKit/Sources/NookBarPlatform/WallpaperSampler.swift"
    static let capture = "NookBarKit/Sources/NookBarPlatform/MenuBarCapture.swift"

    /// Each token and the files of the shipped code that may hold it.
    static let owners: [(token: String, files: Set<String>)] = [
        ("desktopImageURL", [sampler]),
        ("desktopImageOptions", [sampler]),
        ("CGImageSourceCreate", [sampler]),
        // R5.d of slice 14: pictures only through ScreenCaptureKit, and the bar's measure leaves NookBar's windows out.
        ("CGWindowListCreateImage", []),
        ("CGDisplayCreateImage", []),
        ("excludingWindows", [capture]),
    ]

    /// The style's files, which never write a preference, of NookBar's or another domain (STYLE-08, R7.e), and never
    /// log, so that no path or colour can reach the log (INV5).
    static let styleFiles = [
        sampler, "NookBarKit/Sources/NookBarCore/Style.swift", "NookBarKit/Sources/NookBarCore/StyleSettings.swift",
        "NookBarKit/Sources/NookBarCore/StyleGeometry.swift", "NookBarKit/Sources/NookBarCore/StyleContrast.swift",
        "NookBarKit/Sources/NookBarCore/StylePills.swift", capture,
    ]
    static let forbidden = ["UserDefaults", "CFPreferences", "defaults write", "NookBarLog", "os_log", "print("]

    @Test("the desktop picture and its decoding stay in the sampler", .tags(.negative))
    func ownedCalls() throws {
        let files = try SourceScan.shippedFiles()
        var problems: [String] = []
        for (token, owners) in Self.owners {
            for file in files where file.text.contains(token) && !owners.contains(file.path) {
                problems.append("\(file.path): \(token)")
            }
        }
        #expect(problems.isEmpty, "\(problems.joined(separator: "\n"))")
        let texts = Dictionary(files.map { ($0.path, $0.text) }, uniquingKeysWith: { a, _ in a })
        for (token, owners) in Self.owners {
            #expect(owners.allSatisfy { texts[$0]?.contains(token) == true }, "\(token)")
        }
    }

    @Test("R7.e: the style's files write no preference and log nothing", .tags(.negative))
    func noPreferencesNoLogs() throws {
        let texts = Dictionary(
            try SourceScan.shippedFiles().map { ($0.path, $0.text) }, uniquingKeysWith: { a, _ in a })
        for path in Self.styleFiles {
            let text = try #require(texts[path], "\(path) is missing")
            for token in Self.forbidden {
                #expect(!text.contains(token), "\(path): \(token)")
            }
        }
    }
}
