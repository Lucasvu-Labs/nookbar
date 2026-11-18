import AppKit
import NookBarCore
import SwiftUI

/// The rows Settings › Appearance draws, in order (STYLE-10; R5, R8, R10 to R12 of slice 11): what the edited style and
/// its state call for, so that a test reads them without drawing the pane.
enum AppearanceRow: Equatable {
    case perDisplay
    case displayPicker
    case presets
    case layoutMode
    case splitNote
    case fill
    /// A colour well of the fill: a solid's one, or a gradient's left (0) and right (1).
    case color(Int)
    case material
    case glass
    case tint
    case surfaceHint
    /// The contrast warning, with its ratio to one decimal (R5).
    case contrastWarning(Double)
    /// macOS draws a material or Liquid Glass opaque (R10, R12.b).
    case opaqueNote
    case radius
    case horizontalInset
    case verticalInset
    case borderWidth
    case borderColor
    case shadow
    case blackoutNotch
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
        rows += [.presets, .layoutMode]
        if style.notes.contains(.splitNeedsAccessibility) {
            rows.append(.splitNote)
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
        if !style.hasVisibleSurface {
            rows.append(.surfaceHint)
        }
        rows += [.radius, .horizontalInset, .verticalInset, .borderWidth]
        if edited.borderWidth > 0 {
            rows.append(.borderColor)
        }
        rows.append(.shadow)
        rows.append(.blackoutNotch)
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

    private func isPresetSelected(_ preset: StylePreset) -> Bool {
        let matchesLayout = style.target != .shared || style.settings.layoutMode == preset.layoutMode
        return style.editedStyle == preset.style && matchesLayout
    }

    var body: some View {
        let rows = AppearanceRow.rows(for: style)
        let hasSurface = style.hasVisibleSurface
        let insetsDisabled = !hasSurface || (style.target == .shared && style.settings.layoutMode == .pills)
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
            Section(String(localized: "Presets", bundle: .module)) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(StylePreset.allCases, id: \.self) { preset in
                        PresetCard(
                            preset: preset,
                            title: Self.name(of: preset),
                            selected: isPresetSelected(preset),
                            select: { style.applyPreset(preset) }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
            Section(String(localized: "Bar Style", bundle: .module)) {
                Picker(
                    String(localized: "Bar Layout", bundle: .module),
                    selection: Binding<StyleLayoutMode>(
                        get: { style.settings.layoutMode },
                        set: { mode in style.selectLayoutMode(mode) })
                ) {
                    ForEach(StyleLayoutMode.allCases, id: \.self) { mode in
                        Text(Self.name(of: mode)).tag(mode)
                    }
                }
                if rows.contains(.splitNote) {
                    Text(
                        "Split Bar needs Accessibility to find where app menus end and status items begin.",
                        bundle: .module
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                if rows.contains(.pillsNote) {
                    Text("Pills need Accessibility, which shows NookBar where the items are.", bundle: .module)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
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
                if rows.contains(.surfaceHint) {
                    Label(
                        String(
                            localized:
                                "Choose a Fill or add a Border to make corners, insets and shadows visible on the menu bar.",
                            bundle: .module),
                        systemImage: "info.circle"
                    )
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
            }
            Section(String(localized: "Shape", bundle: .module)) {
                LabeledContent(String(localized: "Corner Radius", bundle: .module)) {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { style.editedStyle.cornerRadius },
                                set: { value in style.edit { $0.cornerRadius = value } }
                            ), in: MenuBarStyle.radii, step: 1
                        )
                        .disabled(!hasSurface)
                        Text(Self.points(style.editedStyle.cornerRadius)).monospacedDigit().frame(
                            width: 44, alignment: .trailing)
                    }
                }
                .opacity(hasSurface ? 1 : 0.55)
                LabeledContent(String(localized: "Horizontal Inset", bundle: .module)) {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { style.editedStyle.horizontalInset },
                                set: { value in style.edit { $0.horizontalInset = value } }
                            ), in: MenuBarStyle.horizontalInsets, step: 1
                        )
                        .disabled(insetsDisabled)
                        Text(Self.points(style.editedStyle.horizontalInset)).monospacedDigit().frame(
                            width: 44, alignment: .trailing)
                    }
                }
                .opacity(insetsDisabled ? 0.55 : 1)
                LabeledContent(String(localized: "Vertical Inset", bundle: .module)) {
                    HStack {
                        Slider(
                            value: Binding(
                                get: { style.editedStyle.verticalInset },
                                set: { value in style.edit { $0.verticalInset = value } }
                            ), in: MenuBarStyle.verticalInsets, step: 0.5
                        )
                        .disabled(insetsDisabled)
                        Text(Self.points(style.editedStyle.verticalInset)).monospacedDigit().frame(
                            width: 44, alignment: .trailing)
                    }
                }
                .opacity(insetsDisabled ? 0.55 : 1)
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
                    isOn: Binding(get: { style.editedStyle.shadow }, set: { on in style.edit { $0.shadow = on } })
                )
                .disabled(!hasSurface && !style.editedStyle.shadow)
                .opacity(!hasSurface && !style.editedStyle.shadow ? 0.55 : 1)
                Toggle(
                    String(localized: "Black Out Notch", bundle: .module),
                    isOn: Binding(
                        get: { style.editedStyle.blackoutNotch },
                        set: { on in style.edit { $0.blackoutNotch = on } })
                )
                .disabled(!style.hasNotchedDisplay && !style.editedStyle.blackoutNotch)
                if !style.hasNotchedDisplay {
                    Text("Applies only on displays with a camera notch.", bundle: .module)
                        .font(.callout)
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

    static func name(of mode: StyleLayoutMode) -> String {
        switch mode {
        case .fullBar: String(localized: "Full Bar", bundle: .module)
        case .splitBar: String(localized: "Split Bar", bundle: .module)
        case .pills: String(localized: "Pills Behind Items", bundle: .module)
        }
    }

    static func name(of preset: StylePreset) -> String {
        switch preset {
        case .macOSLook: String(localized: "macOS Look", bundle: .module)
        case .liquidIndigo: String(localized: "Liquid Indigo", bundle: .module)
        case .obsidianSplit: String(localized: "Obsidian Split", bundle: .module)
        case .frostedPills: String(localized: "Frosted Pills", bundle: .module)
        case .notchStealth: String(localized: "Notch Stealth", bundle: .module)
        case .warmSunset: String(localized: "Warm Sunset", bundle: .module)
        }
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

/// A uniform 3×2 preset tile with a miniature bar silhouette and selection state (`R1.c`).
private struct PresetCard: View {
    let preset: StylePreset
    let title: String
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            VStack(spacing: 6) {
                preview
                    .frame(height: 24)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
                HStack(spacing: 4) {
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(title)
                        .font(.callout.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? .primary : .secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        selected ? Color.accentColor : Color.primary.opacity(0.10),
                        lineWidth: selected ? 1.5 : 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.25, green: 0.40, blue: 0.64),
                    Color(red: 0.72, green: 0.58, blue: 0.44),
                ],
                startPoint: .leading,
                endPoint: .trailing)
            switch preset {
            case .macOSLook:
                barDots(leading: 2, trailing: 3)
                    .padding(.horizontal, 8)
            case .liquidIndigo:
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(red: 0.28, green: 0.30, blue: 0.68).opacity(0.72))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.32), lineWidth: 0.75)
                    )
                    .overlay(barDots(leading: 2, trailing: 3).padding(.horizontal, 5))
                    .padding(3)
            case .obsidianSplit:
                HStack(spacing: 12) {
                    Capsule()
                        .fill(Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.88))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75))
                        .frame(width: 36)
                        .overlay(barDots(leading: 2, trailing: 0).padding(.horizontal, 5))
                    Spacer(minLength: 8)
                    Capsule()
                        .fill(Color(red: 0.08, green: 0.08, blue: 0.11).opacity(0.88))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75))
                        .frame(width: 44)
                        .overlay(barDots(leading: 0, trailing: 3).padding(.horizontal, 5))
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 3.5)
            case .frostedPills:
                HStack(spacing: 3) {
                    barDots(leading: 2, trailing: 0)
                    Spacer(minLength: 4)
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(Color.white.opacity(0.42))
                            .overlay(
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5)
                            )
                            .frame(width: 11, height: 14)
                    }
                }
                .padding(.horizontal, 6)
            case .notchStealth:
                ZStack {
                    Color.black
                    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                        .fill(Color.white.opacity(0.16))
                        .frame(width: 24, height: 10)
                    barDots(leading: 2, trailing: 3)
                        .padding(.horizontal, 8)
                }
            case .warmSunset:
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.62, green: 0.22, blue: 0.36).opacity(0.86),
                                Color(red: 0.22, green: 0.26, blue: 0.54).opacity(0.86),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color(red: 1, green: 0.85, blue: 0.75).opacity(0.32), lineWidth: 0.75)
                    )
                    .overlay(barDots(leading: 2, trailing: 3).padding(.horizontal, 5))
                    .padding(3)
            }
        }
    }

    private func barDots(leading: Int, trailing: Int) -> some View {
        HStack(spacing: 3) {
            if leading > 0 {
                HStack(spacing: 3) {
                    ForEach(0..<leading, id: \.self) { index in
                        Capsule()
                            .fill(Color.white.opacity(0.88))
                            .frame(width: index == 0 ? 10 : 14, height: 3)
                    }
                }
            }
            if leading > 0 && trailing > 0 {
                Spacer(minLength: 4)
            }
            if trailing > 0 {
                HStack(spacing: 3) {
                    ForEach(0..<trailing, id: \.self) { _ in
                        Circle()
                            .fill(Color.white.opacity(0.92))
                            .frame(width: 4, height: 4)
                    }
                }
            }
        }
    }
}
