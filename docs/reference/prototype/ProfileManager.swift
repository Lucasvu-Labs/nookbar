//
//  ProfileManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Manages multi-profile configurations (e.g., Work, Home, Screen Recording, Presentation),
//               profile switching, JSON import/export, and macOS Focus Mode automatic binding.
//

import Foundation

public struct ItemZoneAssignment: Codable, Equatable {
    public let itemId: String
    public let zone: MenuBarZone
    public let orderIndex: Int
}

public struct Profile: Identifiable, Codable, Equatable {
    public let id: UUID
    public var name: String
    public var iconSymbol: String
    public var assignments: [ItemZoneAssignment]
    public var boundFocusModeId: String?
    public var isDefault: Bool
    
    public init(
        id: UUID = UUID(),
        name: String,
        iconSymbol: String = "menubar.rectangle",
        assignments: [ItemZoneAssignment] = [],
        boundFocusModeId: String? = nil,
        isDefault: Bool = false
    ) {
        self.id = id
        self.name = name
        self.iconSymbol = iconSymbol
        self.assignments = assignments
        self.boundFocusModeId = boundFocusModeId
        self.isDefault = isDefault
    }
}

public final class ProfileManager {
    public static let shared = ProfileManager()
    
    public private(set) var profiles: [Profile] = []
    public private(set) var activeProfile: Profile?
    
    private init() {
        self.profiles = loadProfiles()
        if let defaultProfile = profiles.first(where: { $0.isDefault }) ?? profiles.first {
            self.activeProfile = defaultProfile
        }
    }
    
    // MARK: - Load Profiles (Function 1/8)
    /// Loads saved profiles from PersistenceManager or generates default profiles if none exist.
    public func loadProfiles() -> [Profile] {
        let loaded = PersistenceManager.shared.fetchProfiles()
        if !loaded.isEmpty {
            return loaded
        }
        
        // Generate Default Fallback Profile
        let defaultProfile = Profile(name: "Default", iconSymbol: "laptopcomputer", isDefault: true)
        let workProfile = Profile(name: "Work", iconSymbol: "briefcase.fill")
        let recordingProfile = Profile(name: "Recording", iconSymbol: "record.circle")
        
        let initialProfiles = [defaultProfile, workProfile, recordingProfile]
        PersistenceManager.shared.saveProfiles(initialProfiles)
        return initialProfiles
    }
    
    // MARK: - Create Profile (Function 2/8)
    /// Creates a new profile with the given name and symbol icon.
    public func createProfile(name: String, icon: String) -> Profile {
        let newProfile = Profile(name: name, iconSymbol: icon)
        profiles.append(newProfile)
        PersistenceManager.shared.saveProfiles(profiles)
        LoggerService.shared.log(level: .info, category: "ProfileManager", message: "Created new profile: \(name)")
        return newProfile
    }
    
    // MARK: - Delete Profile (Function 3/8)
    /// Removes a profile by ID unless it is the default profile.
    public func deleteProfile(id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        if profiles[index].isDefault {
            LoggerService.shared.log(level: .warning, category: "ProfileManager", message: "Cannot delete default profile.")
            return
        }
        
        profiles.remove(at: index)
        PersistenceManager.shared.saveProfiles(profiles)
        
        // If deleted profile was active, revert to default
        if activeProfile?.id == id {
            if let fallback = profiles.first(where: { $0.isDefault }) ?? profiles.first {
                switchToProfile(id: fallback.id)
            }
        }
    }
    
    // MARK: - Switch to Profile (Function 4/8)
    /// Sets active profile by ID and applies its zone layout to the system menu bar.
    public func switchToProfile(id: UUID) {
        guard let target = profiles.first(where: { $0.id == id }) else { return }
        self.activeProfile = target
        AppConfiguration.shared.currentActiveProfileId = target.id
        AppConfiguration.shared.saveToDefaults()
        
        applyProfileLayout(profile: target)
        LoggerService.shared.log(level: .info, category: "ProfileManager", message: "Switched active profile to: \(target.name)")
    }
    
    // MARK: - Apply Profile Layout (Function 5/8)
    /// Dispatches layout reordering and zone assignments to LayoutEngine.
    public func applyProfileLayout(profile: Profile) {
        for assignment in profile.assignments {
            LayoutEngine.shared.reorderItem(
                itemId: assignment.itemId,
                toIndex: assignment.orderIndex,
                in: assignment.zone
            )
        }
        
        // Re-evaluate divider states on MainActor
        DispatchQueue.main.async {
            StatusItemCoordinator.shared.collapseZone(zone: .hidden)
            StatusItemCoordinator.shared.collapseZone(zone: .alwaysHidden)
        }
    }
    
    // MARK: - Export Profiles JSON (Function 6/8)
    /// Serializes all profile configurations to UTF-8 encoded JSON data for backup or sharing.
    public func exportProfilesJSON() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        do {
            return try encoder.encode(profiles)
        } catch {
            LoggerService.shared.log(level: .error, category: "ProfileManager", message: "Failed to encode profiles JSON: \(error.localizedDescription)")
            return Data()
        }
    }
    
    // MARK: - Import Profiles JSON (Function 7/8)
    /// Deserializes and validates profiles JSON, replacing or merging with current profiles.
    public func importProfilesJSON(data: Data) throws {
        let decoder = JSONDecoder()
        let imported = try decoder.decode([Profile].self, from: data)
        guard !imported.isEmpty else {
            throw NSError(domain: "ProfileManager", code: 400, userInfo: [NSLocalizedDescriptionKey: "Empty profile payload."])
        }
        
        self.profiles = imported
        PersistenceManager.shared.saveProfiles(profiles)
        if let first = profiles.first {
            switchToProfile(id: first.id)
        }
        LoggerService.shared.log(level: .info, category: "ProfileManager", message: "Successfully imported \(imported.count) profiles.")
    }
    
    // MARK: - Bind Focus Mode (Function 8/8)
    /// Links a macOS Focus Filter identifier (e.g. "com.apple.focus.work") to auto-switch to this profile.
    public func bindFocusMode(focusModeId: String, profileId: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == profileId }) else { return }
        profiles[index].boundFocusModeId = focusModeId
        PersistenceManager.shared.saveProfiles(profiles)
        LoggerService.shared.log(level: .info, category: "ProfileManager", message: "Bound Focus Mode '\(focusModeId)' to profile '\(profiles[index].name)'")
    }
}
