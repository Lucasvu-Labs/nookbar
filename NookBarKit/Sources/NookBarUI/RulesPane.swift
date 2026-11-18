import AppKit
import NookBarCore
import SwiftUI

/// Settings › Rules (slice 9, SPEC-FURL-2026-11-18-003 R3): the rules with their state, Test Rule, Add Rule…, the
/// editor with stateful revert / Choose App… / Use Current Wi-Fi / Display picker, Approve…, the rule log with Clear,
/// and the automation links with Open Focus Settings.
struct RulesPane: View {
    @Bindable var rules: RulesController
    @Bindable var permissions: PermissionsModel
    var appIcon: (String) -> NSImage? = { _ in nil }
    @State private var deleting: Rule?

    var body: some View {
        Form {
            Section {
                notes
                if rules.rules.isEmpty {
                    Text(
                        "No rules yet. A rule shows a zone, an item's zone or a profile when something happens.",
                        bundle: .module
                    )
                    .foregroundStyle(.secondary)
                }
                ForEach(rules.rules) { rule in
                    RuleRow(
                        rule: rule, rules: rules, permissions: permissions, edit: { rules.openEditor(rule) },
                        approve: { rules.approving = rule }, delete: { deleting = rule })
                }
                HStack {
                    Button(String(localized: "Add Rule…", bundle: .module)) { rules.openEditor(nil) }
                        .disabled(!rules.canAdd)
                    Spacer()
                    Text(String(localized: "\(rules.rules.count) of 200 rules", bundle: .module))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Rules", bundle: .module)
            }
            Section {
                RuleLogList(rules: rules)
            } header: {
                HStack {
                    Text("Rule log", bundle: .module)
                    Spacer()
                    if !rules.log.entries.isEmpty {
                        Button(String(localized: "Clear Log", bundle: .module)) {
                            rules.clearLog()
                        }
                        .controlSize(.small)
                    }
                }
            }
            Section {
                AutomationLinks(rules: rules)
            } header: {
                Text("Automation", bundle: .module)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $rules.editor, onDismiss: { rules.closeEditor() }) { editor in
            RuleEditorSheet(editor: editor, rules: rules, permissions: permissions, appIcon: appIcon) {
                rules.closeEditor()
            }
        }
        .sheet(item: $rules.approving) { rule in
            ApproveSheet(rule: rule, rules: rules) { rules.approving = nil }
        }
        .alert(
            String(localized: "Delete this rule?", bundle: .module),
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            presenting: deleting
        ) { rule in
            Button(String(localized: "Delete", bundle: .module), role: .destructive) {
                rules.delete(rule.id)
                deleting = nil
            }
            Button(String(localized: "Cancel", bundle: .module), role: .cancel) { deleting = nil }
        } message: { rule in
            Text(String(localized: "“\(rule.name)” and its approval go. Its log stays.", bundle: .module))
        }
    }

    @ViewBuilder private var notes: some View {
        if let name = rules.setAsideName {
            Label(
                String(
                    localized: "rules.json could not be read and was kept as \(name). No rule from it runs.",
                    bundle: .module),
                systemImage: "exclamationmark.triangle"
            )
            .fixedSize(horizontal: false, vertical: true)
        }
        if rules.notLoaded > 0 {
            Label(
                String(
                    localized:
                        "\(rules.notLoaded) rules in rules.json could not be read; NookBar keeps them as they are.",
                    bundle: .module),
                systemImage: "info.circle"
            )
            .fixedSize(horizontal: false, vertical: true)
        }
        if let message = rules.message {
            Label(message.text, systemImage: "exclamationmark.circle")
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension RuleEditor: Identifiable {}

/// One rule: its name, event and action, its switch and state, and what the state offers.
private struct RuleRow: View {
    let rule: Rule
    @Bindable var rules: RulesController
    @Bindable var permissions: PermissionsModel
    let edit: () -> Void
    let approve: () -> Void
    let delete: () -> Void

    var body: some View {
        let status = rules.status(of: rule)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(rule.name).font(.headline)
                if rule.revertsWhenEnded {
                    Text("Auto-revert", bundle: .module)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                Toggle(
                    String(localized: "On", bundle: .module),
                    isOn: Binding(get: { rule.isEnabled }, set: { rules.setEnabled(rule.id, $0) })
                )
                .labelsHidden()
            }
            Text(rule.trigger.text)
                .foregroundStyle(.secondary)
            Text(
                rule.action.text(
                    profiles: rules.profileChoices, items: rules.itemChoices, revertsWhenEnded: rule.revertsWhenEnded)
            )
            .foregroundStyle(.secondary)
            ViewThatFits(in: .horizontal) {
                HStack {
                    stateLabel(status)
                    Spacer()
                    buttons(status)
                }
                VStack(alignment: .leading, spacing: 6) {
                    stateLabel(status)
                    HStack {
                        Spacer()
                        buttons(status)
                    }
                }
            }
        }
    }

    private func stateLabel(_ status: RuleStatus) -> some View {
        Label(status.text, systemImage: status == .active ? "checkmark.circle" : "exclamationmark.circle")
            .foregroundStyle(status == .active ? Color.green : Color.secondary)
    }

    @ViewBuilder
    private func buttons(_ status: RuleStatus) -> some View {
        if rule.trigger.needsApproval, rules.approved[rule.id] != true {
            Button(String(localized: "Approve…", bundle: .module), action: approve)
        }
        if status == .needsAutomation {
            Button(String(localized: "Allow…", bundle: .module)) {
                Task { await rules.allowAutomation(rule.id) }
            }
        }
        if case .needs(let permission) = status {
            if permissions.offersAllow(permission) {
                Button(String(localized: "Grant…", bundle: .module)) { permissions.allow(permission) }
            }
            Button(String(localized: "Open Permissions", bundle: .module)) { rules.openPermissions() }
        }
        Button(String(localized: "Test Rule", bundle: .module)) { rules.testRule(rule.id) }
        if rule.trigger.source != nil {
            Button(String(localized: "Edit…", bundle: .module), action: edit)
        }
        Button(String(localized: "Delete…", bundle: .module), action: delete)
    }
}

/// The rule log, newest first, in the interface's language (R8).
private struct RuleLogList: View {
    @Bindable var rules: RulesController

    var body: some View {
        if rules.log.entries.isEmpty {
            Text("Nothing yet. What each rule does shows here.", bundle: .module)
                .foregroundStyle(.secondary)
        } else {
            let names = Dictionary(rules.rules.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            ForEach(Array(rules.log.entries.enumerated()), id: \.offset) { _, entry in
                HStack(alignment: .firstTextBaseline) {
                    Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text(names[entry.rule] ?? String(localized: "A deleted rule", bundle: .module))
                    Spacer()
                    Text(entry.outcome.text)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

/// Open Focus Settings and the `nookbar://` links, each with Copy and Run (R10).
private struct AutomationLinks: View {
    @Bindable var rules: RulesController

    var body: some View {
        HStack {
            Text("Add NookBar's Focus filter or an automation in System Settings › Focus.", bundle: .module)
                .foregroundStyle(.secondary)
            Spacer()
            Button(String(localized: "Open Focus Settings", bundle: .module)) { rules.openFocusSettings() }
        }
        ForEach(Array(rules.links().enumerated()), id: \.offset) { _, command in
            if let link = command.link {
                HStack {
                    VStack(alignment: .leading) {
                        Text(command.linkTitle(profiles: rules.profileChoices))
                        Text(link)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button(
                        rules.copiedLink == link
                            ? String(localized: "Copied", bundle: .module) : String(localized: "Copy", bundle: .module)
                    ) { rules.copy(command) }
                    Button(String(localized: "Run", bundle: .module)) { rules.run(command) }
                }
            }
        }
    }
}

/// The editor (R1, R3): Save checks the rule and approves a command the user typed (R4).
private struct RuleEditorSheet: View {
    @Bindable var editor: RuleEditor
    @Bindable var rules: RulesController
    @Bindable var permissions: PermissionsModel
    let appIcon: (String) -> NSImage?
    let close: () -> Void
    @State private var problem: RuleEditError?
    @State private var saving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                editor.isNew
                    ? String(localized: "New Rule", bundle: .module) : String(localized: "Edit Rule", bundle: .module)
            )
            .font(.title3.bold())
            Form {
                TextField(String(localized: "Name", bundle: .module), text: $editor.name)
                Picker(String(localized: "When", bundle: .module), selection: $editor.triggerKind) {
                    ForEach(RuleEditor.TriggerKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .onChange(of: editor.triggerKind) {
                    rules.editing(editor.trigger)
                    if !editor.supportsRevert {
                        editor.revertsWhenEnded = false
                    }
                }
                TriggerFields(editor: editor, rules: rules, permissions: permissions, appIcon: appIcon)
                if editor.supportsRevert {
                    Toggle(
                        String(localized: "Revert when condition ends", bundle: .module),
                        isOn: $editor.revertsWhenEnded)
                }
                Picker(String(localized: "Then", bundle: .module), selection: $editor.actionKind) {
                    ForEach(RuleEditor.ActionKind.allCases, id: \.self) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                ActionFields(editor: editor, rules: rules)
            }
            .formStyle(.grouped)
            if let problem {
                Label(problem.text, systemImage: "exclamationmark.circle")
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel", bundle: .module), role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Save", bundle: .module)) { save() }
                    .disabled(saving)
            }
        }
        .padding(20)
        .frame(minWidth: 540, minHeight: 540)
    }

    private func save() {
        switch editor.build() {
        case .failure(let error):
            problem = error
        case .success(let rule):
            saving = true
            Task {
                let error = await rules.save(rule, typedCommand: editor.commandTyped)
                saving = false
                problem = error
                if error == nil {
                    close()
                }
            }
        }
    }
}

/// The fields of the event the editor shows.
private struct TriggerFields: View {
    @Bindable var editor: RuleEditor
    @Bindable var rules: RulesController
    @Bindable var permissions: PermissionsModel
    let appIcon: (String) -> NSImage?

    var body: some View {
        switch editor.triggerKind {
        case .appLaunched, .appQuit, .appActivated:
            AppBundlePickerField(
                bundleIdentifier: $editor.bundleIdentifier, forScript: false, editor: editor, rules: rules,
                appIcon: appIcon)
        case .battery:
            Stepper(
                String(localized: "Below \(editor.batteryPercent) %", bundle: .module), value: $editor.batteryPercent,
                in: RuleLimits.batteryPercent, step: 5)
        case .adapter:
            Picker(String(localized: "Power adapter", bundle: .module), selection: $editor.adapterConnected) {
                Text("Connected", bundle: .module).tag(true)
                Text("Disconnected", bundle: .module).tag(false)
            }
        case .wifi, .wifiNotMatching:
            HStack {
                TextField(String(localized: "Network name", bundle: .module), text: $editor.networkName)
                if let current = rules.currentWiFiName, !current.isEmpty {
                    Button(String(localized: "Use Current Wi-Fi", bundle: .module)) {
                        editor.networkName = current
                    }
                    .fixedSize()
                }
            }
            PermissionNote(permission: .location, permissions: permissions)
        case .wifiDisconnected:
            PermissionNote(permission: .location, permissions: permissions)
        case .bluetooth, .bluetoothDisconnected:
            Toggle(String(localized: "Any device", bundle: .module), isOn: $editor.anyDevice)
            if !editor.anyDevice {
                TextField(String(localized: "Device name contains", bundle: .module), text: $editor.deviceText)
            }
            PermissionNote(permission: .bluetooth, permissions: permissions)
        case .displayConnected:
            let choices = mergedDisplayChoices
            Picker(String(localized: "Display", bundle: .module), selection: $editor.selectedDisplay) {
                Text("Choose a display", bundle: .module).tag(DisplayKey?.none)
                ForEach(choices, id: \.key) { choice in
                    Text(choice.name).tag(DisplayKey?.some(choice.key))
                }
            }
            .onChange(of: editor.selectedDisplay) {
                editor.selectedDisplayName = choices.first { $0.key == editor.selectedDisplay }?.name
            }
        case .systemAppearance:
            Picker(String(localized: "Appearance", bundle: .module), selection: $editor.darkAppearance) {
                Text("Dark Mode", bundle: .module).tag(true)
                Text("Light Mode", bundle: .module).tag(false)
            }
        case .timeWindow:
            MinutePicker(title: String(localized: "Starts", bundle: .module), minute: $editor.startMinute)
            MinutePicker(title: String(localized: "Ends", bundle: .module), minute: $editor.endMinute)
            WeekdayToggles(weekdays: $editor.weekdays)
        case .icon:
            Picker(String(localized: "Item", bundle: .module), selection: $editor.iconItem) {
                Text("Choose an item", bundle: .module).tag(ItemKey?.none)
                ForEach(rules.itemChoices) { member in
                    Text(member.displayTitle).tag(ItemKey?.some(member.key))
                }
                if let current = editor.iconItem, !rules.itemChoices.contains(where: { $0.key == current }) {
                    Text(current.text).tag(ItemKey?.some(current))
                }
            }
            Stepper(
                String(localized: "Every \(editor.iconIntervalSeconds) seconds", bundle: .module),
                value: $editor.iconIntervalSeconds, in: RuleLimits.iconIntervalSeconds, step: 10)
            Toggle(String(localized: "Check Icon Changes", bundle: .module), isOn: $rules.checkIconChanges)
            Text(
                "Rules with an icon change take a picture of their item from time to time, which needs Screen Recording.",
                bundle: .module
            )
            .font(.callout)
            .foregroundStyle(.secondary)
        case .appleScript:
            AppBundlePickerField(
                bundleIdentifier: $editor.scriptTarget, forScript: true, editor: editor, rules: rules, appIcon: appIcon)
            VStack(alignment: .leading, spacing: 4) {
                TextField(String(localized: "Script", bundle: .module), text: $editor.script, axis: .vertical)
                    .lineLimit(1...6)
                    .font(.body.monospaced())
                Text(
                    "Runs one line with osascript while the app is open and lets NookBar control it; press Allow… on the rule to let it. A script that talks to another app can make macOS ask about that app at any time. Saving approves the script you typed.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Stepper(
                String(localized: "Check every \(editor.intervalMinutes) min", bundle: .module),
                value: $editor.intervalMinutes, in: 1...1440)
        case .shell:
            VStack(alignment: .leading, spacing: 4) {
                TextField(
                    String(localized: "Command", bundle: .module), text: $editor.command, axis: .vertical
                )
                .lineLimit(1...6)
                .font(.body.monospaced())
                Text(
                    "Runs as zsh -f with only the system's tools on its path; give other tools their full path. Saving approves the command you typed.",
                    bundle: .module
                )
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Stepper(
                String(localized: "Check every \(editor.intervalMinutes) min", bundle: .module),
                value: $editor.intervalMinutes, in: 1...1440)
        }
    }

    private var mergedDisplayChoices: [(key: DisplayKey, name: String)] {
        var result = rules.displayChoices()
        if let saved = editor.selectedDisplay, saved != .unset, !result.contains(where: { $0.key == saved }) {
            result.insert((key: saved, name: editor.selectedDisplayName ?? saved.uuid), at: 0)
        }
        return result
    }
}

/// Bundle-identifier text field paired with Running Apps menu, Choose App… button, and resolved app badge (`R3`).
private struct AppBundlePickerField: View {
    @Binding var bundleIdentifier: String
    let forScript: Bool
    @Bindable var editor: RuleEditor
    @Bindable var rules: RulesController
    let appIcon: (String) -> NSImage?

    var body: some View {
        let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName =
            trimmed.isEmpty
            ? nil
            : rules.appName(trimmed) ?? rules.appChoices().first(where: { $0.bundle == trimmed })?.name

        LabeledContent(String(localized: "Application", bundle: .module)) {
            HStack(spacing: 8) {
                if !trimmed.isEmpty {
                    HStack(spacing: 6) {
                        if let icon = appIcon(trimmed) {
                            Image(nsImage: icon)
                                .resizable()
                                .frame(width: 18, height: 18)
                        }
                        Text(verbatim: resolvedName ?? trimmed)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                } else {
                    Text("None selected", bundle: .module)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Menu(String(localized: "Running Apps", bundle: .module)) {
                    let choices = rules.appChoices()
                    if choices.isEmpty {
                        Text("No running apps found", bundle: .module)
                    } else {
                        ForEach(choices, id: \.bundle) { app in
                            Button(app.name) {
                                editor.selectApplication(name: app.name, bundle: app.bundle, forScript: forScript)
                            }
                        }
                    }
                }
                .fixedSize()
                if let chooseApp = rules.chooseApp {
                    Button(String(localized: "Choose App…", bundle: .module)) {
                        if let chosen = chooseApp() {
                            editor.selectApplication(name: chosen.name, bundle: chosen.bundle, forScript: forScript)
                        }
                    }
                    .fixedSize()
                }
            }
        }
        TextField(
            String(localized: "Bundle ID", bundle: .module),
            text: $bundleIdentifier,
            prompt: Text(verbatim: "com.apple.finder")
        )
        .textFieldStyle(.roundedBorder)
        .font(.body.monospaced())
    }
}

/// The fields of the action the editor shows.
private struct ActionFields: View {
    @Bindable var editor: RuleEditor
    @Bindable var rules: RulesController

    var body: some View {
        switch editor.actionKind {
        case .showHidden, .showAlwaysHidden, .showItem:
            if editor.actionKind == .showItem {
                Picker(String(localized: "Item", bundle: .module), selection: $editor.item) {
                    Text("Choose an item", bundle: .module).tag(ItemKey?.none)
                    ForEach(rules.itemChoices) { member in
                        Text(member.displayTitle).tag(ItemKey?.some(member.key))
                    }
                    if let current = editor.item, !rules.itemChoices.contains(where: { $0.key == current }) {
                        Text(current.text).tag(ItemKey?.some(current))
                    }
                }
            }
            if editor.supportsRevert, editor.revertsWhenEnded {
                Text("Stays shown while the condition holds, then closes automatically.", bundle: .module)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                if editor.triggerKind == .timeWindow {
                    Toggle(String(localized: "Until the window ends", bundle: .module), isOn: $editor.untilWindowEnds)
                }
                if editor.triggerKind != .timeWindow || !editor.untilWindowEnds {
                    Stepper(
                        String(localized: "For \(editor.seconds) s", bundle: .module), value: $editor.seconds,
                        in: RuleLimits.showSeconds, step: 5)
                }
            }
        case .switchProfile:
            Picker(String(localized: "Profile", bundle: .module), selection: $editor.profile) {
                Text("Choose a profile", bundle: .module).tag(UUID?.none)
                ForEach(rules.profileChoices, id: \.id) { profile in
                    Text(profile.name).tag(UUID?.some(profile.id))
                }
            }
        }
    }
}

/// Location or Bluetooth in the editor: what it is for, and Grant… while it is not granted (RULE-16, PERM-05).
private struct PermissionNote: View {
    let permission: Permission
    @Bindable var permissions: PermissionsModel

    var body: some View {
        let state = permissions.state(of: permission)
        if state != .granted {
            HStack {
                Text(permission.purpose)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if permissions.offersAllow(permission) {
                    Button(String(localized: "Grant…", bundle: .module)) { permissions.allow(permission) }
                }
            }
        }
    }
}

/// A time of day, in minutes after midnight, with the system's clock style.
private struct MinutePicker: View {
    let title: String
    @Binding var minute: Int

    var body: some View {
        DatePicker(
            title,
            selection: Binding(
                get: {
                    Calendar.current.date(
                        bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date(timeIntervalSince1970: 0))
                        ?? Date()
                },
                set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                }),
            displayedComponents: .hourAndMinute)
    }
}

/// The days a window holds; none chosen is every day.
private struct WeekdayToggles: View {
    @Binding var weekdays: Set<Int>

    var body: some View {
        HStack {
            Text("Days", bundle: .module)
            Spacer()
            ForEach(1...7, id: \.self) { day in
                Toggle(
                    Calendar.current.veryShortWeekdaySymbols[day - 1],
                    isOn: Binding(
                        get: { weekdays.contains(day) },
                        set: { on in
                            if on {
                                weekdays.insert(day)
                            } else {
                                weekdays.remove(day)
                            }
                        })
                )
                .toggleStyle(.button)
            }
        }
        if weekdays.isEmpty {
            Text("Every day", bundle: .module)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

/// Approve…: the whole command, or an AppleScript rule's whole script with its app, monospaced, wrapped and scrollable,
/// and an Approve button with no Return shortcut (ADR-FURL-2026-10-22-006, ADR-FURL-2026-11-10-004).
private struct ApproveSheet: View {
    let rule: Rule
    @Bindable var rules: RulesController
    let close: () -> Void
    @State private var approving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(
                isScript
                    ? String(localized: "Approve this script?", bundle: .module)
                    : String(localized: "Approve this command?", bundle: .module)
            )
            .font(.title3.bold())
            Text(
                isScript
                    ? String(
                        localized:
                            "Another program wrote or changed this rule's script, or its app changed. Approve it only if you wrote it or trust it: it runs as you, with NookBar's permissions.",
                        bundle: .module)
                    : String(
                        localized:
                            "Another program wrote or changed this rule's command. Approve it only if you wrote it or trust it: it runs as you, with NookBar's permissions.",
                        bundle: .module)
            )
            .fixedSize(horizontal: false, vertical: true)
            if case .appleScript(_, let target) = shown {
                Text(String(localized: "App: \(target)", bundle: .module))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
            ScrollView {
                Text(text)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(minHeight: 80, maxHeight: 200)
            .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            if let problem = CommandText.problem(in: text) {
                Label(
                    isScript ? RuleEditError.script(problem).text : RuleEditError.command(problem).text,
                    systemImage: "exclamationmark.circle")
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel", bundle: .module), role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                Button(String(localized: "Approve", bundle: .module)) {
                    guard let shown else { return }
                    approving = true
                    Task {
                        _ = await rules.approve(rule.id, shown: shown)
                        approving = false
                        close()
                    }
                }
                .disabled(approving || shown == nil || CommandText.problem(in: text) != nil)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var shown: ApprovedText? {
        switch rule.trigger {
        case .shellCommand(let check): .shell(check.command)
        case .appleScript(let check): .appleScript(check.script, target: check.target)
        default: nil
        }
    }

    private var isScript: Bool {
        if case .appleScript = shown {
            return true
        }
        return false
    }

    private var text: String {
        switch shown {
        case .shell(let command): command
        case .appleScript(let script, _): script
        case nil: ""
        }
    }
}

// MARK: - Words

extension RuleEditor.TriggerKind {
    var title: String {
        switch self {
        case .appLaunched: String(localized: "An app opens", bundle: .module)
        case .appQuit: String(localized: "An app quits", bundle: .module)
        case .appActivated: String(localized: "An app comes to the front", bundle: .module)
        case .battery: String(localized: "The battery falls below", bundle: .module)
        case .adapter: String(localized: "The power adapter changes", bundle: .module)
        case .wifi: String(localized: "This Mac joins a Wi-Fi network", bundle: .module)
        case .wifiDisconnected: String(localized: "Wi-Fi disconnects", bundle: .module)
        case .wifiNotMatching: String(localized: "Wi-Fi is not a network", bundle: .module)
        case .bluetooth: String(localized: "A Bluetooth device connects", bundle: .module)
        case .bluetoothDisconnected: String(localized: "A Bluetooth device disconnects", bundle: .module)
        case .displayConnected: String(localized: "A display connects", bundle: .module)
        case .systemAppearance: String(localized: "Appearance changes", bundle: .module)
        case .timeWindow: String(localized: "A time window starts", bundle: .module)
        case .shell: String(localized: "A shell command succeeds", bundle: .module)
        case .icon: String(localized: "An item's icon changes", bundle: .module)
        case .appleScript: String(localized: "An AppleScript returns true", bundle: .module)
        }
    }
}

extension RuleEditor.ActionKind {
    var title: String {
        switch self {
        case .showHidden: String(localized: "Show Hidden", bundle: .module)
        case .showAlwaysHidden: String(localized: "Show Always Hidden", bundle: .module)
        case .showItem: String(localized: "Show an item's zone", bundle: .module)
        case .switchProfile: String(localized: "Switch to a profile", bundle: .module)
        }
    }
}

extension RuleTrigger {
    var text: String {
        switch self {
        case .appLaunched(let bundle): String(localized: "When \(bundle) opens", bundle: .module)
        case .appQuit(let bundle): String(localized: "When \(bundle) quits", bundle: .module)
        case .appActivated(let bundle): String(localized: "When \(bundle) comes to the front", bundle: .module)
        case .batteryBelow(let percent): String(localized: "When the battery falls below \(percent) %", bundle: .module)
        case .powerAdapter(true): String(localized: "When the power adapter is connected", bundle: .module)
        case .powerAdapter(false): String(localized: "When the power adapter is disconnected", bundle: .module)
        case .wifiJoined(let network): String(localized: "When this Mac joins “\(network)”", bundle: .module)
        case .wifiDisconnected: String(localized: "When Wi-Fi disconnects", bundle: .module)
        case .wifiNotMatching(let network): String(localized: "When Wi-Fi is not “\(network)”", bundle: .module)
        case .bluetoothConnected(nil): String(localized: "When any Bluetooth device connects", bundle: .module)
        case .bluetoothConnected(let part?):
            String(localized: "When a device named like “\(part)” connects", bundle: .module)
        case .bluetoothDisconnected(nil): String(localized: "When any Bluetooth device disconnects", bundle: .module)
        case .bluetoothDisconnected(let part?):
            String(localized: "When a device named like “\(part)” disconnects", bundle: .module)
        case .displayConnected(let display, let name):
            String(localized: "When display \(name ?? display.uuid) connects", bundle: .module)
        case .systemAppearance(true): String(localized: "When Dark Mode is on", bundle: .module)
        case .systemAppearance(false): String(localized: "When Light Mode is on", bundle: .module)
        case .timeWindow(let window):
            String(
                localized:
                    "Every day it holds, from \(Self.time(window.startMinute)) to \(Self.time(window.endMinute))",
                bundle: .module)
                + (window.weekdays.isEmpty ? "" : " (\(Self.days(window.weekdays)))")
        case .shellCommand(let check):
            String(
                localized: "When “\(check.command)” succeeds, checked every \(check.intervalSeconds / 60) min",
                bundle: .module)
        case .iconChanged(_, let interval):
            String(localized: "When an item's icon changes, checked every \(interval) s", bundle: .module)
        case .appleScript(let check):
            String(
                localized:
                    "When “\(check.script)” returns true in \(check.target), checked every \(check.intervalSeconds / 60) min",
                bundle: .module)
        }
    }

    static func time(_ minute: Int) -> String {
        let date =
            Calendar.current.date(
                bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date(timeIntervalSince1970: 0))
            ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func days(_ weekdays: Set<Int>) -> String {
        weekdays.sorted().map { Calendar.current.shortWeekdaySymbols[$0 - 1] }.joined(separator: ", ")
    }
}

extension RuleAction {
    func text(profiles: [(id: UUID, name: String)], items: [BarMember], revertsWhenEnded: Bool = false) -> String {
        switch self {
        case .showZone(let zone, let seconds):
            let name =
                zone == .alwaysHidden
                ? String(localized: "Always Hidden", bundle: .module) : String(localized: "Hidden", bundle: .module)
            if revertsWhenEnded {
                return String(localized: "Hold \(name) shown while condition holds", bundle: .module)
            }
            return seconds.map { String(localized: "Show \(name) for \($0) s", bundle: .module) }
                ?? String(localized: "Show \(name) until the window ends", bundle: .module)
        case .showItem(let key, let seconds):
            let name = items.first { $0.key == key }?.displayTitle ?? key.text
            if revertsWhenEnded {
                return String(localized: "Hold \(name)'s zone shown while condition holds", bundle: .module)
            }
            return seconds.map { String(localized: "Show \(name)'s zone for \($0) s", bundle: .module) }
                ?? String(localized: "Show \(name)'s zone until the window ends", bundle: .module)
        case .switchProfile(let id):
            let name = profiles.first { $0.id == id }?.name ?? String(localized: "a deleted profile", bundle: .module)
            if revertsWhenEnded {
                return String(
                    localized: "Switch to \(name) and revert when condition ends", bundle: .module)
            }
            return String(localized: "Switch to \(name)", bundle: .module)
        }
    }
}

extension RuleStatus {
    var text: String {
        switch self {
        case .active: String(localized: "Active", bundle: .module)
        case .off: String(localized: "Off", bundle: .module)
        case .notApproved: String(localized: "Not approved", bundle: .module)
        case .needs(.location): String(localized: "Needs Location access", bundle: .module)
        case .needs(.bluetooth): String(localized: "Needs Bluetooth access", bundle: .module)
        case .needs: String(localized: "Needs a permission", bundle: .module)
        case .noBattery: String(localized: "This Mac has no battery", bundle: .module)
        case .waitingForStableName: String(localized: "Waiting for a stable item name", bundle: .module)
        case .profileNotFound: String(localized: "Profile not found", bundle: .module)
        case .unsupported: String(localized: "Not supported yet", bundle: .module)
        case .needsAutomation: String(localized: "Needs Automation access", bundle: .module)
        }
    }
}

extension RuleOutcome {
    var text: String {
        switch self {
        case .showedZone(let zone, let seconds):
            let name =
                zone == .alwaysHidden
                ? String(localized: "Always Hidden", bundle: .module) : String(localized: "Hidden", bundle: .module)
            return seconds.map { String(localized: "Showed \(name) for \($0) s", bundle: .module) }
                ?? String(localized: "Showed \(name) until the window ended", bundle: .module)
        case .showedItem(let seconds):
            return seconds.map { String(localized: "Showed an item for \($0) s", bundle: .module) }
                ?? String(localized: "Showed an item until the window ended", bundle: .module)
        case .heldZone(let zone):
            let name =
                zone == .alwaysHidden
                ? String(localized: "Always Hidden", bundle: .module) : String(localized: "Hidden", bundle: .module)
            return String(localized: "Held \(name) while condition held", bundle: .module)
        case .heldItem:
            return String(localized: "Held an item while condition held", bundle: .module)
        case .switchedProfile: return String(localized: "Switched profile", bundle: .module)
        case .revertedProfile: return String(localized: "Reverted to previous profile", bundle: .module)
        case .skipped(.notApproved): return String(localized: "Skipped: the command is not approved", bundle: .module)
        case .skipped(.needsLocation): return String(localized: "Skipped: needs Location access", bundle: .module)
        case .skipped(.needsBluetooth): return String(localized: "Skipped: needs Bluetooth access", bundle: .module)
        case .skipped(.needsAccessibility): return String(localized: "Skipped: needs Accessibility", bundle: .module)
        case .skipped(.identityUnstable): return String(localized: "Skipped: item identity not stable", bundle: .module)
        case .skipped(.needsAutomation): return String(localized: "Skipped: needs Automation access", bundle: .module)
        case .failed(.itemNotFound):
            return String(localized: "Failed: the item is not in the menu bar", bundle: .module)
        case .failed(.profileNotFound):
            return String(localized: "Failed: the profile no longer exists", bundle: .module)
        case .failed(.profileRefused):
            return String(localized: "Failed: the profile could not be switched to", bundle: .module)
        }
    }
}

extension RuleEditError {
    var text: String {
        switch self {
        case .name(.empty): String(localized: "Give the rule a name.", bundle: .module)
        case .name(.tooLong): String(localized: "A rule's name has at most 64 characters.", bundle: .module)
        case .name(.invalidCharacters):
            String(localized: "A rule's name can't hold tabs or line breaks.", bundle: .module)
        case .missingApp:
            String(localized: "Give the app's bundle identifier, such as com.apple.finder.", bundle: .module)
        case .invalidNetwork: String(localized: "Give the network's name, at most 32 bytes.", bundle: .module)
        case .missingDevice: String(localized: "Give part of the device's name, or choose Any device.", bundle: .module)
        case .missingDisplay: String(localized: "Choose a display.", bundle: .module)
        case .sameStartAndEnd: String(localized: "The window must end at another time than it starts.", bundle: .module)
        case .command(.empty): String(localized: "Give the command to check.", bundle: .module)
        case .command(.tooLong): String(localized: "A command has at most 2,000 characters.", bundle: .module)
        case .command(.hiddenCharacters):
            String(
                localized:
                    "The command holds a hidden character, such as a line break or a direction mark, so it can't be approved.",
                bundle: .module)
        case .script(.empty): String(localized: "Give the script to check.", bundle: .module)
        case .script(.tooLong): String(localized: "A script has at most 2,000 characters.", bundle: .module)
        case .script(.hiddenCharacters):
            String(
                localized:
                    "The script holds a hidden character, such as a line break or a direction mark, so it can't be approved. Write it on one line.",
                bundle: .module)
        case .missingProfile: String(localized: "Choose a profile.", bundle: .module)
        case .missingItem: String(localized: "Choose an item.", bundle: .module)
        case .limitReached: String(localized: "NookBar keeps at most 200 rules.", bundle: .module)
        }
    }
}

extension RulesMessage {
    var text: String {
        switch self {
        case .refused(let error): error.text
        case .approvalFailed(let code):
            String(
                localized:
                    "The command could not be approved: the keychain answered \(Int(code)). It is saved, not approved.",
                bundle: .module)
        case .commandChanged:
            String(
                localized: "The command changed while it was shown, so it was not approved. Read it again first.",
                bundle: .module)
        case .focusSettingsDidNotOpen:
            String(
                localized: "System Settings did not open at Focus. Open it at System Settings › Focus.", bundle: .module
            )
        case .openAppFirst(let app):
            String(
                localized: "Open \(app) first, then press Allow… again: macOS answers only for an app that is running.",
                bundle: .module)
        case .automationUnavailable(let code):
            String(localized: "macOS gave no answer about Automation: status \(Int(code)).", bundle: .module)
        }
    }
}

extension Command {
    func linkTitle(profiles: [(id: UUID, name: String)]) -> String {
        switch self {
        case .toggle(.alwaysHidden): String(localized: "Show or hide Always Hidden", bundle: .module)
        case .toggle: String(localized: "Show or hide Hidden", bundle: .module)
        case .show(_, let seconds): String(localized: "Show Hidden for \(seconds) s", bundle: .module)
        case .hide: String(localized: "Hide the zones", bundle: .module)
        case .openSecondaryBar: String(localized: "Open the secondary bar", bundle: .module)
        case .openQuickSearch: String(localized: "Open Quick Search", bundle: .module)
        case .openSettings: String(localized: "Open Settings › Rules", bundle: .module)
        case .toggleFocusMode: String(localized: "Turn Focus Mode on or off", bundle: .module)
        case .switchProfile(.id(let id)):
            String(localized: "Switch to \(profiles.first { $0.id == id }?.name ?? "")", bundle: .module)
        case .switchProfile(.name(let name)): String(localized: "Switch to \(name)", bundle: .module)
        case .clickItem, .clickItemKey, .listItems: ""
        }
    }
}
