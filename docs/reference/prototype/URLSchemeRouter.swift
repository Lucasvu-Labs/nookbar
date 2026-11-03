//
//  URLSchemeRouter.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Automation Layer
//  Description: Parses incoming furl:// URL requests (e.g. furl://toggle?zone=hidden,
//               furl://search?query=wifi, furl://profile?name=Work) and dispatches to coordinators.
//

import Cocoa

public final class URLSchemeRouter {
    public static let shared = URLSchemeRouter()
    
    private let routeRegex = try! NSRegularExpression(pattern: "^[a-zA-Z]{3,16}$")
    
    private init() {}
    
    // MARK: - Route Incoming URL (Function 1/5)
    /// Dispatches furl:// action URLs based on host/path and query parameters.
    public func route(url: URL) {
        guard url.scheme?.lowercased() == "furl" else { return }
        
        let action = url.host?.lowercased() ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        
        // Strict regex route verification to prevent command injection
        let range = NSRange(location: 0, length: action.utf16.count)
        guard routeRegex.firstMatch(in: action, options: [], range: range) != nil else {
            LoggerService.shared.log(level: .warning, category: "Router", message: "Rejected invalid URL route format: \(action)")
            return
        }
        
        let queryParams = extractQueryParameters(from: url)
        LoggerService.shared.log(level: .info, category: "Router", message: "Routing action: '\(action)' with params: \(queryParams)")
        
        switch action {
        case "toggle":
            handleToggleAction(queryParameters: queryParams)
        case "show":
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.expandZone(zone: .hidden)
            }
        case "hide":
            DispatchQueue.main.async {
                StatusItemCoordinator.shared.collapseZone(zone: .hidden)
            }
        case "search":
            handleSearchAction(queryParameters: queryParams)
        case "profile":
            handleProfileApplyAction(queryParameters: queryParams)
        case "preferences", "settings":
            handlePreferencesAction(queryParameters: queryParams)
        default:
            LoggerService.shared.log(level: .warning, category: "Router", message: "Unknown URL action: \(action)")
        }
    }
    
    // MARK: - Handle Toggle Action (Function 2/5)
    /// Handles `furl://toggle?zone=hidden` or `furl://toggle?zone=alwaysHidden`.
    public func handleToggleAction(queryParameters: [String: String]) {
        let zone = queryParameters["zone"]?.lowercased() ?? "hidden"
        DispatchQueue.main.async {
            if zone == "alwayshidden" {
                StatusItemCoordinator.shared.toggleAlwaysHiddenZone()
            } else {
                StatusItemCoordinator.shared.toggleHiddenZone()
            }
        }
    }
    
    // MARK: - Handle Search Action (Function 3/5)
    /// Handles `furl://search?query=vpn` to summon Quick Search with prefilled text.
    public func handleSearchAction(queryParameters: [String: String]) {
        let rawQuery = queryParameters["query"] ?? ""
        let initialQuery = String(rawQuery.prefix(100)).trimmingCharacters(in: .controlCharacters)
        DispatchQueue.main.async {
            QuickSearchPalette.shared.present()
            if !initialQuery.isEmpty {
                QuickSearchViewModel.shared.searchQuery = initialQuery
            }
        }
    }
    
    // MARK: - Handle Profile Apply Action (Function 4/5)
    /// Handles `furl://profile?name=Work` to switch profiles via Shortcuts or scripts.
    public func handleProfileApplyAction(queryParameters: [String: String]) {
        guard let name = queryParameters["name"] else { return }
        let profiles = ProfileManager.shared.profiles
        if let match = profiles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
            DispatchQueue.main.async {
                ProfileManager.shared.switchToProfile(id: match.id)
            }
        }
    }
    
    // MARK: - Handle Preferences Action (Function 5/5)
    /// Handles `furl://preferences?pane=general` to open Settings.
    public func handlePreferencesAction(queryParameters: [String: String]) {
        DispatchQueue.main.async {
            StatusItemCoordinator.shared.openSettingsAction()
        }
    }
    
    // MARK: - Helper to Extract Query Parameters
    private func extractQueryParameters(from url: URL) -> [String: String] {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let queryItems = components.queryItems else {
            return [:]
        }
        
        var dict: [String: String] = [:]
        for item in queryItems {
            dict[item.name] = item.value ?? ""
        }
        return dict
    }
}
