//
//  QuickSearchPalette.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Floating Spotlight-style search HUD window that allows users to fuzzy-search
//               any menu bar item and trigger click actions via keyboard navigation.
//

import Cocoa
import SwiftUI

// Custom NSPanel subclass permitting borderless window to become Key Window for keyboard input
public final class SearchPalettePanel: NSPanel {
    public override var canBecomeKey: Bool { true }
    public override var canBecomeMain: Bool { true }
}

public final class QuickSearchPalette: NSWindowController {
    public static let shared = QuickSearchPalette()
    
    private var panel: NSPanel?
    public private(set) var isPresented: Bool = false
    
    // MARK: - Initializer (Function 1/3)
    /// Builds the centered, borderless, floating search palette window.
    private init() {
        let width: CGFloat = 560.0
        let height: CGFloat = 340.0
        let frame = NSRect(x: 0, y: 0, width: width, height: height)
        
        let searchPanel = SearchPalettePanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        
        searchPanel.isFloatingPanel = true
        searchPanel.level = .floating
        searchPanel.isOpaque = false
        searchPanel.backgroundColor = .clear
        searchPanel.hasShadow = true
        searchPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        
        super.init(window: searchPanel)
        self.panel = searchPanel
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Present Palette (Function 2/3)
    /// Centers palette on the main screen, loads ViewModel, and animates entry.
    public func present() {
        guard let panel = panel, let screen = NSScreen.main else { return }
        
        QuickSearchViewModel.shared.reset()
        QuickSearchViewModel.shared.performSearch(query: "")
        
        let screenFrame = screen.visibleFrame
        let x = screenFrame.midX - (panel.frame.width / 2.0)
        let y = screenFrame.midY + 80.0 // Position slightly above dead center (Raycast/Spotlight ergonomics)
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        
        panel.contentView = NSHostingView(rootView: QuickSearchView())
        panel.alphaValue = 0.0
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1.0
        }
        
        self.isPresented = true
        LoggerService.shared.log(level: .info, category: "QuickSearch", message: "Presented Quick Search palette.")
    }
    
    // MARK: - Dismiss Palette (Function 3/3)
    /// Fades out palette and resigns key window status.
    public func dismiss() {
        guard let panel = panel, isPresented else { return }
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeIn)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            panel.orderOut(nil)
            self?.isPresented = false
        })
        
        LoggerService.shared.log(level: .info, category: "QuickSearch", message: "Dismissed Quick Search palette.")
    }
}

// MARK: - QuickSearch View Container Stub with Complete Keyboard Navigation
struct QuickSearchView: View {
    @ObservedObject var viewModel = QuickSearchViewModel.shared
    @FocusState private var isFieldFocused: Bool
    
    var body: some View {
        VStack(spacing: 0) {
            TextField("Search menu bar items...", text: $viewModel.searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 18, weight: .regular))
                .padding(14)
                .focused($isFieldFocused)
                .onSubmit {
                    viewModel.activateCurrentSelection()
                    QuickSearchPalette.shared.dismiss()
                }
                .onKeyPress(.downArrow) {
                    viewModel.selectNext()
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    viewModel.selectPrevious()
                    return .handled
                }
                .onKeyPress(.escape) {
                    QuickSearchPalette.shared.dismiss()
                    return .handled
                }
            
            Divider()
            
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(viewModel.filteredItems.enumerated()), id: \.element.id) { index, item in
                        HStack {
                            Text(item.itemTitle)
                                .font(.system(size: 14))
                                .fontWeight(index == viewModel.selectedIndex ? .semibold : .regular)
                            Spacer()
                            Text(item.currentZone.rawValue)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                        .padding(.horizontal, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(index == viewModel.selectedIndex ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                        .contentShape(Rectangle())
                        .onTapGesture {
                            viewModel.selectedIndex = index
                            viewModel.activateCurrentSelection()
                            QuickSearchPalette.shared.dismiss()
                        }
                        .id(index)
                    }
                }
                .listStyle(.plain)
                .onChange(of: viewModel.selectedIndex) { _, newIndex in
                    withAnimation(.easeInOut(duration: 0.1)) {
                        proxy.scrollTo(newIndex, anchor: .center)
                    }
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
        )
        .onAppear {
            isFieldFocused = true
        }
    }
}
