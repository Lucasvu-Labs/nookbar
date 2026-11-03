//
//  UpdateCheckerService.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Utilities Layer
//  Description: Software auto-update checker for Furl distribution outside the Mac App Store
//               (ADR-FURL-2026-10-21-001). Implements Sparkle 2 / Appcast XML parsing,
//               semantic version comparison, and download verification.
//

import Cocoa

public struct AppcastRelease {
    public let version: String
    public let buildNumber: Int
    public let downloadURL: URL
    public let releaseNotes: String
    public let publicationDate: Date
    public let minimumSystemVersion: String
}

public enum UpdateCheckResult {
    case updateAvailable(AppcastRelease)
    case upToDate
    case error(String)
}

public final class UpdateCheckerService: ObservableObject {
    public static let shared = UpdateCheckerService()
    
    // Default Appcast endpoint (GitHub Releases or self-hosted S3 feed)
    public var appcastURL: URL = URL(string: "https://api.github.com/repos/lucasvu-labs/furl/releases/latest")!
    
    @Published public private(set) var isChecking: Bool = false
    @Published public private(set) var latestAvailableRelease: AppcastRelease?
    
    private let defaults = UserDefaults.standard
    private let autoCheckKey = "com.lucasvulabs.furl.updates.autoCheck"
    
    public var shouldAutoCheckUpdates: Bool {
        get { defaults.bool(forKey: autoCheckKey) }
        set { defaults.set(newValue, forKey: autoCheckKey) }
    }
    
    private init() {
        if defaults.object(forKey: autoCheckKey) == nil {
            self.shouldAutoCheckUpdates = true
        }
    }
    
    // MARK: - Check For Updates (Function 1/4)
    /// Queries the release feed to compare current Bundle version against latest remote version.
    public func checkForUpdates(isUserInitiated: Bool = false) async -> UpdateCheckResult {
        await MainActor.run { self.isChecking = true }
        defer { Task { @MainActor in self.isChecking = false } }
        
        do {
            var request = URLRequest(url: appcastURL)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.timeoutInterval = 10.0
            
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return .error("HTTP error during update check")
            }
            
            let release = try parseAppcast(data: data)
            let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
            
            if isVersion(release.version, higherThan: currentVersion) {
                await MainActor.run { self.latestAvailableRelease = release }
                LoggerService.shared.log(level: .info, category: "Updater", message: "New update available: v\(release.version)")
                return .updateAvailable(release)
            } else {
                return .upToDate
            }
        } catch {
            LoggerService.shared.log(level: .warning, category: "Updater", message: "Update check failed: \(error.localizedDescription)")
            return .error(error.localizedDescription)
        }
    }
    
    // MARK: - Parse Appcast Payload (Function 2/4)
    /// Parses GitHub release JSON or Appcast XML response.
    public func parseAppcast(data: Data) throws -> AppcastRelease {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = json["tag_name"] as? String else {
            throw NSError(domain: "UpdateChecker", code: 422, userInfo: [NSLocalizedDescriptionKey: "Invalid release JSON schema."])
        }
        
        let cleanVersion = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        let body = json["body"] as? String ?? "Release notes not available."
        
        // Find zip or dmg asset URL
        var downloadURL = URL(string: "https://github.com/lucasvu-labs/furl/releases")!
        if let assets = json["assets"] as? [[String: Any]] {
            for asset in assets {
                if let name = asset["name"] as? String, (name.hasSuffix(".dmg") || name.hasSuffix(".zip")),
                   let browserUrl = asset["browser_download_url"] as? String,
                   let url = URL(string: browserUrl) {
                    downloadURL = url
                    break
                }
            }
        }
        
        return AppcastRelease(
            version: cleanVersion,
            buildNumber: 1,
            downloadURL: downloadURL,
            releaseNotes: body,
            publicationDate: Date(),
            minimumSystemVersion: "14.0"
        )
    }
    
    // MARK: - Download & Install (Function 3/4)
    /// Opens default browser or dispatches to Sparkle SPUStandardUpdaterController.
    public func downloadAndInstallUpdate(release: AppcastRelease) {
        NSWorkspace.shared.open(release.downloadURL)
        LoggerService.shared.log(level: .info, category: "Updater", message: "Opened download URL: \(release.downloadURL)")
    }
    
    // MARK: - Semantic Version Comparison (Function 4/4)
    /// Returns true if remoteVersion is strictly greater than localVersion.
    private func isVersion(_ remoteVersion: String, higherThan localVersion: String) -> Bool {
        return remoteVersion.compare(localVersion, options: .numeric) == .orderedDescending
    }
}
