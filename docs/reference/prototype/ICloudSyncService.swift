//
//  ICloudSyncService.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Storage Layer
//  Description: Synchronizes user profiles, custom rules, and preferences across macOS devices
//               using NSUbiquitousKeyValueStore with timestamp-based conflict resolution.
//

import Foundation

public final class ICloudSyncService {
    public static let shared = ICloudSyncService()
    
    private let kvs = NSUbiquitousKeyValueStore.default
    private var isObserving: Bool = false
    private let localTimestampKey = "com.lucasvulabs.furl.sync.localLastModified"
    
    private init() {}
    
    // MARK: - Start Observing (Function 1/5)
    /// Registers for NSUbiquitousKeyValueStore external change notifications and synchronizes.
    public func startObserving() {
        guard !isObserving else { return }
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCloudChangeNotification(_:)),
            name: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: kvs
        )
        
        kvs.synchronize()
        isObserving = true
        LoggerService.shared.log(level: .info, category: "iCloudSync", message: "Started observing iCloud KVS changes.")
    }
    
    // MARK: - Stop Observing (Function 2/5)
    /// Unregisters notification observer.
    public func stopObserving() {
        NotificationCenter.default.removeObserver(self, name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: kvs)
        isObserving = false
    }
    
    // MARK: - Sync to Cloud (Function 3/5)
    /// Writes a key-value pair along with current modification timestamp to iCloud KVS and updates local timestamp.
    public func syncToCloud(key: String, value: Any) {
        let now = Date().timeIntervalSince1970
        kvs.set(value, forKey: key)
        kvs.set(now, forKey: "\(key)_timestamp")
        kvs.synchronize()
        
        UserDefaults.standard.set(now, forKey: localTimestampKey)
        LoggerService.shared.log(level: .debug, category: "iCloudSync", message: "Synced key '\(key)' to iCloud (ts: \(now)).")
    }
    
    // MARK: - Handle Cloud Change (Function 4/5)
    /// Processes incoming change reasons (serverChange, initialSyncChange).
    @objc private func handleCloudChangeNotification(_ notification: Notification) {
        handleCloudChange(notification: notification)
    }
    
    public func handleCloudChange(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonNumber = userInfo[NSUbiquitousKeyValueStoreChangeReasonKey] as? NSNumber else {
            return
        }
        
        let reason = reasonNumber.intValue
        LoggerService.shared.log(level: .info, category: "iCloudSync", message: "Received iCloud change with reason: \(reason)")
        
        if reason == NSUbiquitousKeyValueStoreServerChange || reason == NSUbiquitousKeyValueStoreInitialSyncChange {
            guard let changedKeys = userInfo[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] else { return }
            
            for key in changedKeys {
                if key == "profiles_payload" {
                    if let cloudData = kvs.data(forKey: key) {
                        let cloudTs = Date(timeIntervalSince1970: kvs.double(forKey: "\(key)_timestamp"))
                        let localTimeInterval = UserDefaults.standard.double(forKey: localTimestampKey)
                        let localTs = Date(timeIntervalSince1970: localTimeInterval > 0 ? localTimeInterval : 0)
                        let localData = ProfileManager.shared.exportProfilesJSON()
                        
                        let winnerData = resolveConflict(localTimestamp: localTs, cloudTimestamp: cloudTs, localData: localData, cloudData: cloudData)
                        try? ProfileManager.shared.importProfilesJSON(data: winnerData)
                    }
                }
            }
        }
    }
    
    // MARK: - Resolve Conflict (Function 5/5)
    /// Resolves conflict between local and cloud data using Last-Write-Wins (LWW) timestamp strategy.
    public func resolveConflict(localTimestamp: Date, cloudTimestamp: Date, localData: Data, cloudData: Data) -> Data {
        if cloudTimestamp > localTimestamp {
            LoggerService.shared.log(level: .info, category: "iCloudSync", message: "Cloud timestamp (\(cloudTimestamp)) is newer than local (\(localTimestamp)). Accepting cloud version.")
            return cloudData
        } else {
            LoggerService.shared.log(level: .info, category: "iCloudSync", message: "Local timestamp (\(localTimestamp)) is newer or equal to cloud (\(cloudTimestamp)). Keeping local version.")
            return localData
        }
    }
}
