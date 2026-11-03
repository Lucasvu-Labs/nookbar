//
//  VisualHashEngine.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: Platform Layer
//  Description: Calculates 64-bit perceptual hashes (pHash) of menu bar icons from 16x16 grayscale
//               luminance buffers and computes Hamming distance to detect visual state changes.
//

import Cocoa
import CoreGraphics

public final class VisualHashEngine {
    public static let shared = VisualHashEngine()
    
    private init() {}
    
    // MARK: - Compute Perceptual Hash (Function 1/3)
    /// Resizes input CGImage to 16x16 grayscale, computes mean luminance μ,
    /// and generates a 64-bit hash (1 bit per pixel comparison: 1 if >= μ, else 0).
    public func computePHash(image: CGImage) -> UInt64 {
        let width = 8
        let height = 8 // 8x8 = 64 bits to fit into native UInt64
        let bytesPerPixel = 1
        let bytesPerRow = width * bytesPerPixel
        var rawData = [UInt8](repeating: 0, count: width * height)
        
        let colorSpace = CGColorSpaceCreateDeviceGray()
        
        // Memory-safe buffer pinning for CGContext rendering
        let renderSuccess: Bool = rawData.withUnsafeMutableBytes { bufferPtr in
            guard let baseAddress = bufferPtr.baseAddress else { return false }
            guard let context = CGContext(
                data: baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
                return false
            }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        
        guard renderSuccess else { return 0 }
        
        // Compute mean luminance
        let sum = rawData.reduce(0) { $0 + Int($1) }
        let mean = sum / (width * height)
        
        // Build 64-bit bitset
        var hash: UInt64 = 0
        for (index, pixel) in rawData.enumerated() {
            if Int(pixel) >= mean {
                hash |= (1 << UInt64(index))
            }
        }
        
        return hash
    }
    
    // MARK: - Hamming Distance (Function 2/3)
    /// Computes the number of differing bits between two 64-bit hashes using hardware population count.
    public func hammingDistance(hash1: UInt64, hash2: UInt64) -> Int {
        let diff = hash1 ^ hash2
        return diff.nonzeroBitCount // Native Swift/LLVM popcount instruction
    }
    
    // MARK: - Check Visual Change (Function 3/3)
    /// Returns true if Hamming distance exceeds the threshold (default 12 bits),
    /// indicating a material visual change (e.g. sync badge, error state, active mute).
    public func hasVisualChange(oldHash: UInt64, newHash: UInt64, threshold: Int = 12) -> Bool {
        let distance = hammingDistance(hash1: oldHash, hash2: newHash)
        return distance >= threshold
    }
}
