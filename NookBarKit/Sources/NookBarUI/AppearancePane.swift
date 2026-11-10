import AppKit
import NookBarCore
import SwiftUI

/// The rows Settings › Appearance draws, in order (STYLE-10; R5, R8, R10 to R12 of slice 11): what the edited style and
/// its state call for, so that a test reads them without drawing the pane.
enum AppearanceRow: Equatable {
    case perDisplay
    case displayPicker
    case fill
    /// A colour well of the fill: a solid's one, or a gradient's left (0) and right (1).
    case color(Int)
    case material
    case glass
    case tint
    /// The contrast warning, with its ratio to one decimal (R5).
    case contrastWarning(Double)
    /// macOS draws a material or Liquid Glass opaque (R10, R12.b).
    case opaqueNote
    case radius
    case borderWidth
    case borderColor
    case shadow
    /// STYLE-09's pills, for every display (R4 of slice 14), and why they draw nothing without Accessibility.
    case pills
    case pillsNote
    /// STYLE-16's Measure the Menu Bar (R5 of slice 14), and its notes.
    case measure
    case measureNeedsScreenRecording
    case measureUnknown
    /// Displays, by their place from 1, where the overlay stood in front of the menu bar and is hidden (R2).
    case covered([Int])
    case macOSLook

    @MainActor
    static func rows(for style: StyleController) -> [AppearanceRow] {
        var rows: [AppearanceRow] = [.perDisplay]
        if style.settings.perDisplay {
            rows.append(.displayPicker)
        }
        rows.append(.fill)
        let edited = style.editedStyle
        switch edited.fill {
        case .none: break
        case .solid: rows.append(.color(0))
        case .gradient: rows += [.color(0), .color(1)]
        case .material: rows.append(.material)
        case .glass: rows += [.glass, .tint]
        }
        if case .ratio(let ratio) = style.contrast, style.contrast.warns {
            rows.append(.contrastWarning((ratio * 10).rounded() / 10))
        }
        if style.notes.contains(.opaqueMaterials) {
            rows.append(.opaqueNote)
        }
        rows += [.radius, .borderWidth]
        if edited.borderWidth > 0 {
            rows.append(.borderColor)
        }
        rows.append(.shadow)
        rows.append(.pills)
        if style.notes.contains(.pillsNeedAccessibility) {
            rows.append(.pillsNote)
        }
        rows.append(.measure)
        if style.notes.contains(.measureNeedsScreenRecording) {
            rows.append(.measureNeedsScreenRecording)
        } else if style.notes.contains(.measureUnknown) {
            rows.append(.measureUnknown)
        }
        if !style.coveredDisplays.isEmpty {
            rows.append(.covered(style.coveredDisplays))
        }
        rows.append(.macOSLook)
        return rows
    }
}

/// Settings › Appearance (STYLE-10, R8 of slice 11): the menu bar's style, applied and saved as it changes.
struct AppearancePane: View {
    @Bindable var style: StyleController

    var body: some View {
        let rows = AppearanceRow.rows(for: style)
        Form {
            Section {
                Toggle(
                    String(localized: "Use a Style for Each Display", bundle: .module),
                    isOn: Binding(get: { style.settings.perDisplay }, set: { style.setPerDisplay($0) }))
                if rows.contains(.displayPicker) {
                    Picker(
                        String(localized: "Display", bundle: .module),
                        selection: Binding<StyleController.Target>(
                            get: { style.target }, set: { (target: StyleController.Target) in style.select(target) })
                    ) {
                        Text("Every Other Display", bundle: .module).tag(StyleController.Target.shared)
                        ForEach(style.displayChoices, id: \.key) { choice in
                            Text(Self.name(of: choice)).tag(StyleController.Target.display(choice.key))
                        }
                    }
                }
            }
            Section(String(localized: "Fill", bundle: .module)) {
                Picker(
                    String(localized: "Fill", bundle: .module),
                    selection: Binding<StyleFill.Kind>(
                        get: { style.editedStyle.fill.kind },
                        set: { (kind: StyleFill.Kind) in style.edit { $0.fill = $0.fill.changed(to: kind) } })
                ) {
                    ForEach(StyleFill.Kind.allCases, id: \.self) { kind in
                        Text(Self.name(of: kind)).tag(kind)
                    }
                }
                ForEach(rows.indices, id: \.self) { index in
                    fillRow(rows[index])
                }
            }
            Section(String(localized: "Shape", bundle: .module)) {
                LabeledContent(String(localized: "Corner Radius", bundle: .module)) {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { style.editedStyle.cornerRadius },
                                set: { value in style.edit { $0.cornerRadius = value } }
                            ), in: MenuBarStyle.radii, step: 1)
                        Text(Self.points(style.editedStyle.cornerRadius)).monospacedDigit().frame(
                            width: 44, alignment: .trailing)
                    }
                }
                LabeledContent(String(localized: "Border", bundle: .module)) {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { style.editedStyle.borderWidth },
                                set: { value in style.edit { $0.borderWidth = value } }
                            ), in: MenuBarStyle.borderWidths, step: 0.5)
                        Text(Self.points(style.editedStyle.borderWidth)).monospacedDigit().frame(
                            width: 44, alignment: .trailing)
                    }
                }
                if rows.contains(.borderColor) {
                    ColorPicker(
                        String(localized: "Border Colour", bundle: .module),
                        selection: colorBinding(get: { $0.borderColor }, set: { $0.borderColor = $1 }),
                        supportsOpacity: true)
                }
                Toggle(
                    String(localized: "Shadow", bundle: .module),
                    isOn: Binding(get: { style.editedStyle.shadow }, set: { on in style.edit { $0.shadow = on } }))
                Toggle(
                    String(localized: "Pills Behind Items", bundle: .module),
                    isOn: Binding(get: { style.settings.pills }, set: { on in style.setPills(on) }))
                if rows.contains(.pillsNote) {
                    Text("Pills need Accessibility, which shows NookBar where the items are.", bundle: .module)
                        .foregroundStyle(.secondary)
                }
                Toggle(
                    String(localized: "Measure the Menu Bar", bundle: .module),
                    isOn: Binding(get: { style.settings.measureMenuBar }, set: { on in style.setMeasureMenuBar(on) }))
                if rows.contains(.measureNeedsScreenRecording) {
                    Text(
                        "Measuring the menu bar needs Screen Recording. Allow it in Settings › Permissions; until then the desktop picture is used.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                } else if rows.contains(.measureUnknown) {
                    Text(
                        "NookBar could not take a picture of the menu bar. If you just allowed Screen Recording, restart NookBar.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                }
            }
            Section {
                ForEach(rows.indices, id: \.self) { index in
                    if case .covered(let displays) = rows[index] {
                        Label(
                            String(
                                format: String(
                                    localized:
                                        "NookBar could not paint behind the menu bar on display %@, so the style is hidden there.",
                                    bundle: .module),
                                displays.map(String.init).formatted(.list(type: .and))),
                            systemImage: "exclamationmark.triangle"
                        )
                        .foregroundStyle(.secondary)
                    }
                }
                Button(String(localized: "Use the macOS Look", bundle: .module)) { style.useMacOSLook() }
                Text(
                    "The style changes no setting of macOS. Use the macOS Look shows the menu bar as Apple draws it.",
                    bundle: .module
                )
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { style.paneShown() }
    }

    /// A row of the fill section: its colour wells, material, glass and tint, the contrast warning and the note.
    @ViewBuilder
    private func fillRow(_ row: AppearanceRow) -> some View {
        switch row {
        case .color(let index):
            ColorPicker(
                Self.wellName(index, of: style.editedStyle.fill),
                selection: colorBinding(
                    get: { $0.fill.colors.indices.contains(index) ? $0.fill.colors[index] : StyleFill.defaultColor },
                    set: { style, color in style.fill = style.fill.replacingColor(at: index, with: color) }),
                supportsOpacity: true)
        case .material:
            Picker(
                String(localized: "Material", bundle: .module),
                selection: Binding<StyleMaterial>(
                    get: {
                        if case .material(let material) = style.editedStyle.fill { return material }
                        return .menu
                    },
                    set: { (material: StyleMaterial) in style.edit { $0.fill = .material(material) } })
            ) {
                ForEach(StyleMaterial.allCases, id: \.self) { material in
                    Text(Self.name(of: material)).tag(material)
                }
            }
        case .glass:
            Picker(
                String(localized: "Glass", bundle: .module),
                selection: Binding<GlassStyle>(
                    get: {
                        if case .glass(let glass, _) = style.editedStyle.fill { return glass }
                        return .regular
                    },
                    set: { (glass: GlassStyle) in
                        style.edit { style in
                            if case .glass(_, let tint) = style.fill { style.fill = .glass(glass, tint: tint) }
                        }
                    })
            ) {
                Text("Regular", bundle: .module).tag(GlassStyle.regular)
                Text("Clear", bundle: .module).tag(GlassStyle.clear)
            }
        case .tint:
            Toggle(
                String(localized: "Tint", bundle: .module),
                isOn: Binding(
                    get: { !style.editedStyle.fill.colors.isEmpty },
                    set: { on in
                        style.edit { style in
                            if case .glass(let glass, _) = style.fill {
                                style.fill = .glass(glass, tint: on ? StyleFill.defaultSecondColor : nil)
                            }
                        }
                    }))
            if !style.editedStyle.fill.colors.isEmpty {
                ColorPicker(
                    String(localized: "Tint Colour", bundle: .module),
                    selection: colorBinding(
                        get: { $0.fill.colors.first ?? StyleFill.defaultSecondColor },
                        set: { style, color in style.fill = style.fill.replacingColor(at: 0, with: color) }),
                    supportsOpacity: true)
            }
        case .contrastWarning(let ratio):
            Label(
                String(
                    format: String(
                        localized:
                            "The menu bar's items may be hard to read on this fill: contrast %@:1, where 3:1 or more reads well.",
                        bundle: .module),
                    ratio.formatted(.number.precision(.fractionLength(1)))),
                systemImage: "exclamationmark.triangle"
            )
            .foregroundStyle(.secondary)
        case .opaqueNote:
            Label(
                String(
                    localized: "Reduce Transparency or Increase Contrast is on, so macOS draws this fill opaque.",
                    bundle: .module),
                systemImage: "info.circle"
            )
            .foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    /// A colour well's binding over the edited style, in sRGB.
    private func colorBinding(
        get: @escaping (MenuBarStyle) -> StyleColor, set: @escaping (inout MenuBarStyle, StyleColor) -> Void
    ) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: get(style.editedStyle).nsColor) },
            set: { color in
                guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return }
                let value = StyleColor(
                    red: srgb.redComponent, green: srgb.greenComponent, blue: srgb.blueComponent,
                    alpha: srgb.alphaComponent)
                style.edit { set(&$0, value) }
            })
    }

    static func name(of kind: StyleFill.Kind) -> String {
        switch kind {
        case .none: String(localized: "None", bundle: .module)
        case .solid: String(localized: "Solid Colour", bundle: .module)
        case .gradient: String(localized: "Gradient", bundle: .module)
        case .material: String(localized: "Material", bundle: .module)
        case .glass: String(localized: "Liquid Glass", bundle: .module)
        }
    }

    static func name(of material: StyleMaterial) -> String {
        switch material {
        case .menu: String(localized: "Menu", bundle: .module)
        case .sidebar: String(localized: "Sidebar", bundle: .module)
        case .hud: String(localized: "HUD", bundle: .module)
        case .underWindow: String(localized: "Under Window", bundle: .module)
        }
    }

    static func wellName(_ index: Int, of fill: StyleFill) -> String {
        guard case .gradient = fill else { return String(localized: "Colour", bundle: .module) }
        return index == 0
            ? String(localized: "Left Colour", bundle: .module) : String(localized: "Right Colour", bundle: .module)
    }

    /// A display in the picker: its name, marked when it is not connected, or Display for one without a name.
    static func name(of choice: StyleController.DisplayChoice) -> String {
        let name = choice.name ?? String(localized: "Display", bundle: .module)
        guard !choice.connected else { return name }
        return String(format: String(localized: "%@ (not connected)", bundle: .module), name)
    }

    static func points(_ value: Double) -> String {
        String(
            format: String(localized: "%@ pt", bundle: .module),
            value.formatted(.number.precision(.fractionLength(0...1))))
    }
}

extension StyleFill {
    /// This fill with its colour at `index` (a solid's, a gradient's left or right, or glass's tint) set to `color`.
    func replacingColor(at index: Int, with color: StyleColor) -> StyleFill {
        switch self {
        case .solid: return .solid(color)
        case .gradient(let left, let right): return index == 0 ? .gradient(color, right) : .gradient(left, color)
        case .glass(let glass, _): return .glass(glass, tint: color)
        default: return self
        }
    }
}
