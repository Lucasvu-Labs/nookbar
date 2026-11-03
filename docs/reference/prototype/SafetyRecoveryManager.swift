//
//  SafetyRecoveryManager.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Utilities Layer
//  Description: Fail-safe recovery coordinator that detects abnormal terminations, crashes,
//               or system panics and immediately resets divider widths to prevent trapping user icons.
//

import Cocoa

public final class SafetyRecoveryManager {
    public static let shared = SafetyRecoveryManager()
    
    private let crashFlagKey = "com.lucasvulabs.furl.safety.runningFlag"
    private let crashCountKey = "com.lucasvulabs.furl.safety.consecutiveCrashCount"
    private let lastCrashReasonKey = "com.lucasvulabs.furl.safety.lastCrashReason"
    
    private let defaults = UserDefaults.standard
    
    // POSIX Atomic Journal Lock File URL
    private var journalLockURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let furlDir = appSupport.appendingPathComponent("com.lucasvulabs.furl", isDirectory: true)
        if !FileManager.default.fileExists(atPath: furlDir.path) {
            try? FileManager.default.createDirectory(at: furlDir, withIntermediateDirectories: true)
        }
        return furlDir.appendingPathComponent("journal.lock")
    }
    
    // In-memory flag signaling StatusItemCoordinator to start in revealed mode on recovery
    public private(set) var shouldStartWithAllZonesRevealed: Bool = false
    
    private init() {}
    
    // MARK: - Startup Sanity Check (Function 1/4)
    /// Checks whether previous run set the running flag without clearing it during normal termination.
    /// Also checks presence of filesystem journal.lock to detect crashes even when cfprefsd was lost.
    public func performStartupSanityCheck() {
        let wasRunningInDefaults = defaults.bool(forKey: crashFlagKey)
        let lockExists = FileManager.default.fileExists(atPath: journalLockURL.path)
        
        let uncleanDetected = wasRunningInDefaults || lockExists
        
        if uncleanDetected {
            let consecutiveCrashes = defaults.integer(forKey: crashCountKey) + 1
            defaults.set(consecutiveCrashes, forKey: crashCountKey)
            self.shouldStartWithAllZonesRevealed = true
            
            LoggerService.shared.log(
                level: .fault,
                category: "SafetyRecovery",
                message: "Unclean shutdown detected! (Defaults: \(wasRunningInDefaults), LockFile: \(lockExists)). Consecutive abnormal exits: \(consecutiveCrashes). Flagging emergency startup with all zones revealed."
            )
            
            // Clear any persisted divider autosave dimensions in UserDefaults
            resetAllDividers()
            
            // Record diagnostic note
            recordCrashDiagnosticLog(reason: "Abnormal process termination on previous launch (unclean exit)")
        } else {
            // Normal previous shutdown; reset consecutive crash counter
            defaults.set(0, forKey: crashCountKey)
            self.shouldStartWithAllZonesRevealed = false
        }
        
        // Acquire / update session lock file atomically
        writeJournalLock()
        
        // Set running flag for current session
        defaults.set(true, forKey: crashFlagKey)
        defaults.synchronize()
    }
    
    // MARK: - Mark Normal Shutdown (Function 2/4)
    /// Clears running flag and unlinks journal.lock when application executes graceful termination.
    public func markNormalShutdown() {
        removeJournalLock()
        defaults.set(false, forKey: crashFlagKey)
        defaults.set(0, forKey: crashCountKey)
        defaults.synchronize()
        LoggerService.shared.log(level: .info, category: "SafetyRecovery", message: "Normal shutdown marked successfully.")
    }
    
    // MARK: - Journal Lock Utilities
    private func writeJournalLock() {
        let pid = ProcessInfo.processInfo.processIdentifier
        let content = "PID:\(pid)\nTIMESTAMP:\(Date().timeIntervalSince1970)\n"
        try? content.write(to: journalLockURL, atomically: true, encoding: .utf8)
    }
    
    private func removeJournalLock() {
        try? FileManager.default.removeItem(at: journalLockURL)
    }
    
    // MARK: - Reset All Dividers (Function 3/4)
    /// Resets all Furl divider lengths to 0.0pt in NSStatusBar and clears saved autosaves.
    public func resetAllDividers() {
        // Reset via StatusItemCoordinator if items already exist
        DispatchQueue.main.async {
            StatusItemCoordinator.shared.collapseAllDividersInstantly()
        }
        
        // Clear persisted autosave dimensions in UserDefaults
        let dictionary = defaults.dictionaryRepresentation()
        for key in dictionary.keys where key.contains("furl.divider") {
            defaults.removeObject(forKey: key)
        }
        defaults.synchronize()
        
        LoggerService.shared.log(level: .info, category: "SafetyRecovery", message: "Cleared all persisted divider settings from UserDefaults.")
    }
    
    // MARK: - Record Crash Diagnostic Log (Function 4/4)
    /// Records diagnostic information for post-mortem analysis.
    public func recordCrashDiagnosticLog(reason: String) {
        let timestamp = ISO8601DateFormatter().string(from: Date())
        let logEntry = "[\(timestamp)] CRASH: \(reason)\n"
        defaults.set(logEntry, forKey: lastCrashReasonKey)
        defaults.synchronize()
        
        LoggerService.shared.log(level: .error, category: "SafetyRecovery", message: "Recorded crash diagnostic: \(reason)")
    }
}
