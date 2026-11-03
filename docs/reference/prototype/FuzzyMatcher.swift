//
//  FuzzyMatcher.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: High-performance fuzzy matching algorithm for Quick Search. Evaluates substring
//               matches, camelCase boundaries, word delimiters, and consecutive character bonuses.
//

import Foundation

public final class FuzzyMatcher {
    public static let shared = FuzzyMatcher()
    
    private init() {}
    
    // MARK: - Compute Fuzzy Score (Function 1/3)
    /// Computes a fuzzy matching score between a search pattern and a target string.
    /// Returns nil if the pattern is not a valid subsequence of the target.
    public func score(pattern: String, target: String) -> Int? {
        guard !pattern.isEmpty else { return 0 }
        guard !target.isEmpty else { return nil }
        
        let pLower = pattern.lowercased()
        let tLower = target.lowercased()
        
        // Fast pre-check: verify all characters exist in order
        guard matchesSequentialCharacters(pattern: pLower, target: tLower) else {
            return nil
        }
        
        let pChars = Array(pLower)
        let tChars = Array(tLower)
        let origChars = Array(target)
        
        var score = 0
        var consecutiveCount = 0
        var tIdx = 0
        var pIdx = 0
        var prevMatchedIdx: Int?
        
        // Perfect prefix match gets an immediate 100-point boost
        if matchesPrefix(pattern: pLower, target: tLower) {
            score += 100
        }
        
        while pIdx < pChars.count && tIdx < tChars.count {
            let pChar = pChars[pIdx]
            let tChar = tChars[tIdx]
            
            if pChar == tChar {
                score += 10 // Base match points
                
                // Bonus 1: Consecutive character match bonus
                if let prev = prevMatchedIdx, prev + 1 == tIdx {
                    consecutiveCount += 1
                    score += consecutiveCount * 5
                } else {
                    consecutiveCount = 0
                }
                
                // Bonus 2: Word boundary bonus (following space, dash, or dot) or initial character
                if tIdx == 0 {
                    score += 20
                } else {
                    let prevChar = origChars[tIdx - 1]
                    if prevChar == " " || prevChar == "-" || prevChar == "_" || prevChar == "." {
                        score += 20
                    }
                }
                
                // Bonus 3: CamelCase boundary bonus
                let originalChar = origChars[tIdx]
                if originalChar.isUppercase {
                    score += 15
                }
                
                prevMatchedIdx = tIdx
                pIdx += 1
            }
            
            tIdx += 1
        }
        
        return score
    }
    
    // MARK: - Matches Prefix (Function 2/3)
    /// Returns true if target begins with pattern (case-insensitive).
    public func matchesPrefix(pattern: String, target: String) -> Bool {
        return target.lowercased().hasPrefix(pattern.lowercased())
    }
    
    // MARK: - Matches Sequential Characters (Function 3/3)
    /// Checks whether all characters in pattern appear sequentially inside target.
    public func matchesSequentialCharacters(pattern: String, target: String) -> Bool {
        let pChars = Array(pattern)
        let tChars = Array(target)
        var pIdx = 0
        var tIdx = 0
        
        while pIdx < pChars.count && tIdx < tChars.count {
            if pChars[pIdx] == tChars[tIdx] {
                pIdx += 1
            }
            tIdx += 1
        }
        
        return pIdx == pChars.count
    }
}
