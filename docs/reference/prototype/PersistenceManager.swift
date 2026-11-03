//
//  PersistenceManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Storage Layer
//  Description: Manages local file-based persistence for profiles, trigger rules, spacers,
//               and item groups in ~/Library/Application Support/Furl/ using atomic JSON writes.
//

import Foundation

public final class PersistenceManager {
    public static let shared = PersistenceManager()
    
    private let fileManager = FileManager.default
    private let appSupportURL: URL
    
    private let profilesFileURL: URL
    private let rulesFileURL: URL
    private let spacersFileURL: URL
    private let groupsFileURL: URL
    
    // MARK: - Initializer (Function 1/5)
    /// Initializes storage directory structure under ~/Library/Application Support/Furl/.
    public init() {
        let baseAppSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.appSupportURL = baseAppSupport.appendingPathComponent("Furl", isDirectory: true)
        
        self.profilesFileURL = appSupportURL.appendingPathComponent("profiles.json")
        self.rulesFileURL = appSupportURL.appendingPathComponent("rules.json")
        self.spacersFileURL = appSupportURL.appendingPathComponent("spacers.json")
        self.groupsFileURL = appSupportURL.appendingPathComponent("groups.json")
        
        // Ensure directory exists
        if !fileManager.fileExists(atPath: appSupportURL.path) {
            try? fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
        }
    }
    
    // MARK: - Save Context (Function 2/5)
    /// Flushes all active in-memory models atomically to their respective JSON files on disk.
    @MainActor
    public func saveContext() {
        saveProfiles(ProfileManager.shared.profiles)
        saveSpacers(SpacersAndGroupsManager.shared.spacers)
        saveGroups(SpacersAndGroupsManager.shared.groups)
        LoggerService.shared.log(level: .debug, category: "Persistence", message: "Saved application state to disk.")
    }
    
    // MARK: - Fetch Profiles (Function 3/5)
    /// Reads and decodes profiles from profiles.json.
    public func fetchProfiles() -> [Profile] {
        guard fileManager.fileExists(atPath: profilesFileURL.path),
              let data = try? Data(contentsOf: profilesFileURL),
              let profiles = try? JSONDecoder().decode([Profile].self, from: data) else {
            return []
        }
        return profiles
    }
    
    // MARK: - Fetch Rules (Function 4/5)
    /// Reads and decodes trigger rules from rules.json.
    public func fetchRules() -> [TriggerRule] {
        guard fileManager.fileExists(atPath: rulesFileURL.path),
              let data = try? Data(contentsOf: rulesFileURL),
              let rules = try? JSONDecoder().decode([TriggerRule].self, from: data) else {
            return []
        }
        return rules
    }
    
    // MARK: - Fetch Spacers (Function 5/5)
    /// Reads and decodes custom spacers from spacers.json.
    public func fetchSpacers() -> [CustomSpacer] {
        guard fileManager.fileExists(atPath: spacersFileURL.path),
              let data = try? Data(contentsOf: spacersFileURL),
              let spacers = try? JSONDecoder().decode([CustomSpacer].self, from: data) else {
            return []
        }
        return spacers
    }
    
    // MARK: - Helper Save Methods
    public func saveProfiles(_ profiles: [Profile]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(profiles) {
            try? data.write(to: profilesFileURL, options: .atomic)
        }
    }
    
    public func saveRules(_ rules: [TriggerRule]) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(rules) {
            try? data.write(to: rulesFileURL, options: .atomic)
        }
    }
    
    public func saveSpacers(_ spacers: [CustomSpacer]) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(spacers) {
            try? data.write(to: spacersFileURL, options: .atomic)
        }
    }
    
    public func saveGroups(_ groups: [ItemGroup]) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(groups) {
            try? data.write(to: groupsFileURL, options: .atomic)
        }
    }
}
