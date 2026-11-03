//
//  MenuBarArrangementView.swift
//  Furl - Native Menu Bar Manager for macOS
//
//  Module: UI Layer
//  Description: Interactive visual arrangement canvas for the Settings window.
//               Allows users to drag-and-drop menu bar icons between Visible, Hidden,
//               and Always Hidden lanes to intuitively customize their layout.
//

import SwiftUI
import UniformTypeIdentifiers

public struct MenuBarArrangementView: View {
    @StateObject private var viewModel = PreferencesViewModel()
    
    public init() {}
    
    public var body: some View {
        VStack(spacing: 20) {
            // Header with search bar and reset button
            HStack {
                Text("Menu Bar Arrangement")
                    .font(.title2)
                    .fontWeight(.bold)
                Spacer()
                TextField("Filter items...", text: $viewModel.searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
                Button("Refresh Items") {
                    viewModel.resetToDefaults()
                }
            }
            .padding(.horizontal)
            
            // 3-Lane Drag & Drop Canvas
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 16) {
                    // Lane 1: Visible Items (Always shown on the right)
                    ArrangementLaneView(
                        title: "Shown (Visible)",
                        subtitle: "Items always visible on the physical menu bar",
                        icon: "eye.fill",
                        tintColor: .blue,
                        zone: .visible,
                        items: viewModel.filterItems(in: .visible),
                        onDropItem: { itemId, targetIdx in
                            viewModel.moveItem(itemId: itemId, fromZone: findItemZone(itemId: itemId), toZone: .visible, destinationIndex: targetIdx)
                        }
                    )
                    
                    // Lane 2: Hidden Items (Revealed when clicking Furl)
                    ArrangementLaneView(
                        title: "Hidden (Collapsible)",
                        subtitle: "Items hidden behind the Furl divider",
                        icon: "eye.slash.fill",
                        tintColor: .orange,
                        zone: .hidden,
                        items: viewModel.filterItems(in: .hidden),
                        onDropItem: { itemId, targetIdx in
                            viewModel.moveItem(itemId: itemId, fromZone: findItemZone(itemId: itemId), toZone: .hidden, destinationIndex: targetIdx)
                        }
                    )
                    
                    // Lane 3: Always Hidden Items (Secondary bar or Option-click only)
                    ArrangementLaneView(
                        title: "Always Hidden",
                        subtitle: "Background utilities never shown on the main bar",
                        icon: "lock.shield.fill",
                        tintColor: .red,
                        zone: .alwaysHidden,
                        items: viewModel.filterItems(in: .alwaysHidden),
                        onDropItem: { itemId, targetIdx in
                            viewModel.moveItem(itemId: itemId, fromZone: findItemZone(itemId: itemId), toZone: .alwaysHidden, destinationIndex: targetIdx)
                        }
                    )
                }
                .padding()
            }
        }
        .onAppear {
            viewModel.loadItems()
        }
    }
    
    private func findItemZone(itemId: String) -> MenuBarZone {
        if viewModel.visibleItems.contains(where: { $0.id == itemId }) { return .visible }
        if viewModel.hiddenItems.contains(where: { $0.id == itemId }) { return .hidden }
        return .alwaysHidden
    }
}

// MARK: - Arrangement Lane Subview
struct ArrangementLaneView: View {
    let title: String
    let subtitle: String
    let icon: String
    let tintColor: Color
    let zone: MenuBarZone
    let items: [MenuBarItemDescriptor]
    let onDropItem: (String, Int) -> Void
    
    @State private var isTargeted: Bool = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: icon)
                    .font(.headline)
                    .foregroundColor(tintColor)
                Spacer()
                Text("\(items.count) items")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
            
            // Flow of item badges
            Group {
                if items.isEmpty {
                    Text("No items in this zone")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 200))], spacing: 10) {
                        ForEach(items) { item in
                            if item.isSystemProtected {
                                DraggableItemCard(item: item)
                            } else {
                                DraggableItemCard(item: item)
                                    .onDrag {
                                        NSItemProvider(object: item.id as NSString)
                                    }
                            }
                        }
                    }
                }
            }
            .padding(12)
            .frame(minHeight: 80)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isTargeted ? tintColor.opacity(0.12) : Color(nsColor: .controlBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(isTargeted ? tintColor : Color.secondary.opacity(0.2), lineWidth: isTargeted ? 2 : 1)
                    )
            )
            .onDrop(of: [UTType.text.identifier], isTargeted: $isTargeted) { providers in
                guard let provider = providers.first else { return false }
                _ = provider.loadObject(ofClass: NSString.self) { string, _ in
                    guard let itemId = string as? String else { return }
                    DispatchQueue.main.async {
                        onDropItem(itemId, items.count)
                    }
                }
                return true
            }
        }
    }
}

// MARK: - Draggable Item Card
struct DraggableItemCard: View {
    let item: MenuBarItemDescriptor
    
    var body: some View {
        HStack(spacing: 8) {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: item.bundleIdentifier).first,
               let icon = app.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .frame(width: 18, height: 18)
                    .foregroundColor(.secondary)
            }
            
            Text(item.itemTitle)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            
            Spacer()
            
            if item.isSystemProtected {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .help("Protected system item")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.06), radius: 2, x: 0, y: 1)
        )
    }
}
