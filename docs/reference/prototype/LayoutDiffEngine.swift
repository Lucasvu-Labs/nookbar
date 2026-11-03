//
//  LayoutDiffEngine.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Core Layer
//  Description: Computes the minimal sequence of Command+Drag operations needed to transition
//               from an arbitrary current menu bar item order to a target profile order using LCS.
//

import Foundation

public struct DragOperation: Equatable {
    public let itemId: String
    public let sourceIndex: Int
    public let destinationIndex: Int
}

public final class LayoutDiffEngine {
    public static let shared = LayoutDiffEngine()
    
    private init() {}
    
    // MARK: - Calculate Minimal Drags (Function 1/3)
    /// Given the current ordered item IDs and target ordered item IDs, calculates the minimum number
    /// of drag-and-drop operations by keeping the Longest Common Subsequence (LCS) stationary.
    public func calculateMinimalDrags(current: [String], target: [String]) -> [DragOperation] {
        guard current != target else { return [] }
        
        // Filter target to only include items currently present in the menu bar
        let currentSet = Set(current)
        let filteredTarget = target.filter { currentSet.contains($0) }
        
        // Step 1: Compute Longest Common Subsequence (items that do NOT need to move)
        let lcs = computeLCS(a: current, b: filteredTarget)
        
        // Step 2: Generate optimal drag sequence for items not in LCS
        let dragSequence = generateDragSequence(current: current, target: filteredTarget, lcs: lcs)
        
        LoggerService.shared.log(
            level: .info,
            category: "LayoutDiffEngine",
            message: "Calculated \(dragSequence.count) minimal drag operations (LCS preserved \(lcs.count) items)."
        )
        return dragSequence
    }
    
    // MARK: - Compute LCS (Function 2/3)
    /// Classic dynamic programming solution for Longest Common Subsequence of item identifiers.
    public func computeLCS(a: [String], b: [String]) -> [String] {
        let m = a.count
        let n = b.count
        guard m > 0 && n > 0 else { return [] }
        
        // DP table of size (m+1) x (n+1)
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        
        for i in 1...m {
            for j in 1...n {
                if a[i - 1] == b[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1] + 1
                } else {
                    dp[i][j] = max(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }
        
        // Backtrack to extract the actual common subsequence
        var lcs: [String] = []
        var i = m
        var j = n
        
        while i > 0 && j > 0 {
            if a[i - 1] == b[j - 1] {
                lcs.append(a[i - 1])
                i -= 1
                j -= 1
            } else if dp[i - 1][j] >= dp[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }
        
        return lcs.reversed()
    }
    
    // MARK: - Generate Drag Sequence (Function 3/3)
    /// Simulates array mutations to derive exact source and destination indices for each drag.
    public func generateDragSequence(current: [String], target: [String], lcs: [String]) -> [DragOperation] {
        var working = current
        var operations: [DragOperation] = []
        let lcsSet = Set(lcs)
        
        // Move items not in LCS into their target relative positions
        for targetIndex in 0..<target.count {
            let itemId = target[targetIndex]
            if !lcsSet.contains(itemId) {
                if let currentIndex = working.firstIndex(of: itemId), currentIndex != targetIndex {
                    let op = DragOperation(itemId: itemId, sourceIndex: currentIndex, destinationIndex: targetIndex)
                    operations.append(op)
                    
                    // Apply mutation to working array
                    working.remove(at: currentIndex)
                    let safeTargetIndex = min(targetIndex, working.count)
                    working.insert(itemId, at: safeTargetIndex)
                }
            }
        }
        
        return operations
    }
}
