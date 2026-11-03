//
//  QuickSearchViewModel.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Manages search queries, calls FuzzyMatcher to filter and score menu bar items,
//               tracks list selection index, and triggers click delegation on Enter.
//

import SwiftUI
import Combine

@MainActor
public final class QuickSearchViewModel: ObservableObject {
    public static let shared = QuickSearchViewModel()
    
    @Published public var searchQuery: String = "" {
        didSet {
            performSearch(query: searchQuery)
        }
    }
    
    @Published public var filteredItems: [MenuBarItemDescriptor] = []
    @Published public var selectedIndex: Int = 0
    
    private var allScannedItems: [MenuBarItemDescriptor] = []
    
    private init() {}
    
    // MARK: - Perform Search (Function 1/5)
    /// Filters and ranks menu bar items using FuzzyMatcher scores.
    public func performSearch(query: String) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Refresh scanned items from LayoutEngine
        self.allScannedItems = LayoutEngine.shared.getItems(in: .visible) +
                               LayoutEngine.shared.getItems(in: .hidden) +
                               LayoutEngine.shared.getItems(in: .alwaysHidden)
        
        if trimmed.isEmpty {
            self.filteredItems = allScannedItems
            self.selectedIndex = 0
            return
        }
        
        var scoredItems: [(item: MenuBarItemDescriptor, score: Int)] = []
        for item in allScannedItems {
            if let score = FuzzyMatcher.shared.score(pattern: trimmed, target: item.itemTitle) {
                scoredItems.append((item, score))
            }
        }
        
        // Sort descending by match score
        scoredItems.sort { $0.score > $1.score }
        self.filteredItems = scoredItems.map { $0.item }
        self.selectedIndex = 0
    }
    
    // MARK: - Select Next (Function 2/5)
    /// Advances selection down one row (Down Arrow / Ctrl+N).
    public func selectNext() {
        guard !filteredItems.isEmpty else { return }
        selectedIndex = min(selectedIndex + 1, filteredItems.count - 1)
    }
    
    // MARK: - Select Previous (Function 3/5)
    /// Advances selection up one row (Up Arrow / Ctrl+P).
    public func selectPrevious() {
        guard !filteredItems.isEmpty else { return }
        selectedIndex = max(selectedIndex - 1, 0)
    }
    
    // MARK: - Activate Current Selection (Function 4/5)
    /// Dispatches click delegation to the currently selected item and dismisses the search palette.
    public func activateCurrentSelection() {
        guard !filteredItems.isEmpty, selectedIndex >= 0, selectedIndex < filteredItems.count else { return }
        let targetItem = filteredItems[selectedIndex]
        
        QuickSearchPalette.shared.dismiss()
        ClickDelegator.shared.delegateClick(item: targetItem)
    }
    
    // MARK: - Reset (Function 5/5)
    /// Clears active query and selection state.
    public func reset() {
        self.searchQuery = ""
        self.filteredItems = []
        self.selectedIndex = 0
    }
}
