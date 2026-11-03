//
//  LoggerService.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Utilities Layer
//  Description: Unified logging wrapper using Apple's os.Logger and OSLog APIs.
//               Supports file export of diagnostic logs for troubleshooting.
//

import Foundation
import os.log

public enum LogLevel: String {
    case debug = "DEBUG"
    case info = "INFO"
    case warning = "WARNING"
    case error = "ERROR"
    case fault = "FAULT"
}

public final class LoggerService {
    public static let shared = LoggerService()
    
    private let subsystem = "com.lucasvulabs.furl"
    private var logBuffer: [String] = []
    private let bufferQueue = DispatchQueue(label: "com.lucasvulabs.furl.logger", qos: .utility)
    
    private init() {}
    
    // MARK: - Log Message (Function 1/3)
    /// Emits log to Apple Unified Logging system (Console.app) and maintains in-memory diagnostic buffer.
    public func log(level: LogLevel, category: String, message: String) {
        let logger = Logger(subsystem: subsystem, category: category)
        
        switch level {
        case .debug:
            logger.debug("\(message, privacy: .public)")
        case .info:
            logger.info("\(message, privacy: .public)")
        case .warning:
            logger.warning("\(message, privacy: .public)")
        case .error:
            logger.error("\(message, privacy: .public)")
        case .fault:
            logger.fault("\(message, privacy: .public)")
        }
        
        // Append to in-memory circular buffer for export
        bufferQueue.async {
            let timestamp = ISO8601DateFormatter().string(from: Date())
            let line = "[\(timestamp)] [\(level.rawValue)] [\(category)] \(message)"
            self.logBuffer.append(line)
            if self.logBuffer.count > 500 {
                self.logBuffer.removeFirst()
            }
        }
    }
    
    // MARK: - Export Diagnostic Logs (Function 2/3)
    /// Compiles buffered logs to a timestamped text file in NSTemporaryDirectory() for bug reports.
    public func exportDiagnosticLogs() -> URL {
        var logsToExport: [String] = []
        bufferQueue.sync {
            logsToExport = self.logBuffer
        }
        
        let content = logsToExport.joined(separator: "\n")
        let filename = "furl-diagnostics-\(Int(Date().timeIntervalSince1970)).log"
        let tempURL = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename)
        
        try? content.write(to: tempURL, atomically: true, encoding: .utf8)
        log(level: .info, category: "LoggerService", message: "Exported diagnostic log to: \(tempURL.path)")
        return tempURL
    }
    
    // MARK: - Clear Old Logs (Function 3/3)
    /// Purges archived log files older than a specified number of days from temporary directory.
    public func clearOldLogs(olderThanDays: Int = 7) {
        let fileManager = FileManager.default
        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
        
        guard let files = try? fileManager.contentsOfDirectory(at: tempDir, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return
        }
        
        let cutoffDate = Date().addingTimeInterval(-Double(olderThanDays * 86400))
        
        for file in files where file.lastPathComponent.hasPrefix("furl-diagnostics-") {
            if let attributes = try? fileManager.attributesOfItem(atPath: file.path),
               let modDate = attributes[.modificationDate] as? Date,
               modDate < cutoffDate {
                try? fileManager.removeItem(at: file)
            }
        }
    }
}
