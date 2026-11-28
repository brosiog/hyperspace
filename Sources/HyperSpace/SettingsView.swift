import SwiftUI
import AppKit
import UniformTypeIdentifiers

private let accent = Color(red: 0.24, green: 0.38, blue: 0.96)
private let secondaryText = Color(nsColor: .secondaryLabelColor)
// Explicitly select the property wrapper, including on SDKs that also expose a State macro.
private typealias ViewState<Value> = SwiftUI.State<Value>

enum SettingsPage: String, CaseIterable, Identifiable {
    case windows = "Window layouts", actions = "Apps & shortcuts", preferences = "Preferences"
    var id: String { rawValue }
    var symbol: String {
        switch self { case .windows: return "rectangle.split.2x2"; case .actions: return "command.square"; case .preferences: return "slider.horizontal.3" }
    }
}

struct SettingsView: View {
    @ObservedObject var state: AppState
    @ViewState private var page: SettingsPage = .windows
    @ViewState private var editing: KeyBinding?
    @ViewState private var showReset = false

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if !state.permissionsReady { setupBanner }
                        switch page {
                        case .windows: windowsPage
                        case .actions: actionsPage
                        case .preferences: preferencesPage
                        }
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let notice = state.notice {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                        Text(notice).font(.system(size: 12)).textSelection(.enabled)
                        Spacer(minLength: 0)
                        Button { state.notice = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }.buttonStyle(.plain).accessibilityLabel("Dismiss message")
                    }
                    .padding(14).background(Color.orange.opacity(0.08))
                }
                Divider()
                HStack {
                    Circle().fill(state.active ? Color.green : Color.orange).frame(width: 6, height: 6)
                    Text(state.active ? state.lastAction : (state.configuration.enabled ? "Waiting for macOS access · Open Preferences" : "Paused · Caps Lock works normally"))
                    Spacer()
                    Text("Changes save automatically")
                }
                .font(.system(size: 11)).foregroundStyle(secondaryText).padding(.horizontal, 24).padding(.vertical, 12)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .tint(accent)
        .frame(minWidth: 850, minHeight: 660)
        .sheet(item: $editing, onDismiss: { state.recording = false }) { binding in
            BindingEditor(state: state, initial: binding)
        }
        .confirmationDialog("Restore the default bindings and window spacing?", isPresented: $showReset) {
            Button("Restore defaults", role: .destructive) { state.restoreDefaults() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Export your current settings first if you want to keep a copy.") }
        .transaction {
            $0.animation = nil
            $0.disablesAnimations = true
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(accent.gradient).frame(width: 36, height: 36)
                    Image(systemName: "command").font(.system(size: 21, weight: .medium)).foregroundStyle(.white)
                }
                Text("HyperSpace").font(.system(size: 17, weight: .semibold))
            }.padding(.top, 26).padding(.bottom, 32)
            Text("YOUR WORKSPACE").font(.system(size: 9, weight: .semibold)).tracking(1.5).foregroundStyle(secondaryText).padding(.leading, 10).padding(.bottom, 10)
            ForEach(SettingsPage.allCases) { item in
                Button { page = item } label: {
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).font(.system(size: 14)).frame(width: 18)
                        Text(item.rawValue).font(.system(size: 12, weight: page == item ? .semibold : .regular))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 11)
                    .foregroundStyle(page == item ? accent : Color.primary)
                    .background(page == item ? accent.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).padding(.bottom, 4)
            }
            Spacer()
            VStack(alignment: .leading, spacing: 10) {
                HStack { Keycap(label: "⇪", compact: false); Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(secondaryText); Text("⌃ ⌥ ⇧ ⌘").font(.system(size: 15, weight: .medium, design: .monospaced)) }
                Text("One key. More possibility.").font(.system(size: 11)).foregroundStyle(secondaryText)
            }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Text("HyperSpace \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development")").font(.system(size: 10))
                Spacer()
                Image(systemName: "lock.shield").font(.system(size: 10)).help("Local settings. No account or network access.")
            }.foregroundStyle(secondaryText).padding(.top, 18).padding(.bottom, 20).padding(.horizontal, 3)
        }.padding(.horizontal, 16).frame(width: 195).background(.ultraThinMaterial)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(page.rawValue).font(.system(size: 23, weight: .semibold))
                Text(page == .windows ? "A place for every window." : page == .actions ? "Your favorite things, one chord away." : "Make HyperSpace feel like yours.")
                    .font(.system(size: 12)).foregroundStyle(secondaryText)
            }
            Spacer()
            Toggle(isOn: Binding(get: { state.configuration.enabled }, set: { state.setEnabled($0) })) {
                Text(state.active ? "Hyper on" : state.configuration.enabled ? "Waiting for access" : "Paused").font(.system(size: 11, weight: .medium))
            }.toggleStyle(.switch).controlSize(.small).fixedSize()
        }.padding(.horizontal, 28).padding(.vertical, 23)
    }

    private var setupBanner: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "hand.raised.fill").font(.system(size: 22)).foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 4) {
                Text("Finish permission setup").font(.system(size: 13, weight: .semibold))
                Text("Allow this copy of HyperSpace in macOS Settings to enable window shortcuts.").font(.system(size: 11)).foregroundStyle(secondaryText)
            }
            Spacer(minLength: 4)
            Button("Set up") { page = .preferences }.controlSize(.small)
        }.padding(16).background(accent.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
    }

    private var windowsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("HOLD CAPS LOCK + A KEY").font(.system(size: 10, weight: .semibold)).tracking(1.25).foregroundStyle(secondaryText)
                Spacer()
                Button { newBinding(.leftHalf) } label: { Label("Add binding", systemImage: "plus") }.controlSize(.small)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(state.configuration.bindings.filter { $0.action.isWindow }) { binding in
                    Button { editing = binding } label: {
                        VStack(alignment: .leading, spacing: 13) {
                            HStack(alignment: .top) {
                                LayoutPreview(action: binding.action).frame(width: 62, height: 42)
                                Spacer(minLength: 4)
                                Image(systemName: "pencil").font(.system(size: 9)).foregroundStyle(secondaryText.opacity(0.6))
                            }
                            Text(binding.action.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            HStack(spacing: 4) { Keycap(label: "Caps"); Text("+").font(.system(size: 10)).foregroundStyle(secondaryText); Keycap(label: binding.keyLabel); Spacer(minLength: 0) }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.07), lineWidth: 1))
                        .opacity(binding.enabled ? 1 : 0.5)
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain).help("Edit Caps + \(binding.keyLabel) → \(binding.action.title)")
                }
            }
            if state.configuration.bindings.filter({ $0.action.isWindow }).isEmpty {
                Text("Add a binding to give your windows a new home.").foregroundStyle(secondaryText).padding(.vertical, 30)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle")
                Text("Maximize fills the available desktop. Almost Full leaves a little breathing room. Both keep the Dock and menu bar available.")
            }.font(.system(size: 11)).foregroundStyle(secondaryText).lineSpacing(3)
        }
    }

    private var actionsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("APPS, FOCUS & AUTOMATIONS").font(.system(size: 10, weight: .semibold)).tracking(1.1).foregroundStyle(secondaryText)
                Spacer()
                Button { newBinding(.openApp) } label: { Label("Add action", systemImage: "plus") }.buttonStyle(.borderedProminent).controlSize(.small)
            }
            VStack(spacing: 0) {
                ForEach(state.configuration.bindings.filter { !$0.action.isWindow }) { binding in
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 9).fill(accent.opacity(0.08)).frame(width: 38, height: 38)
                            if binding.action.usesApp && !binding.target.isEmpty {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: binding.target)).resizable().frame(width: 28, height: 28)
                            } else { Image(systemName: binding.action.symbol).font(.system(size: 17)).foregroundStyle(accent) }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(binding.displayTitle).font(.system(size: 13, weight: .medium))
                            Text(binding.action.title).font(.system(size: 11)).foregroundStyle(secondaryText)
                        }
                        Spacer()
                        Keycap(label: "Caps")
                        Text("+").font(.system(size: 11)).foregroundStyle(secondaryText)
                        Keycap(label: binding.keyLabel)
                        Button { editing = binding } label: { Image(systemName: "pencil") }.buttonStyle(.borderless).help("Edit \(binding.displayTitle)").accessibilityLabel("Edit \(binding.displayTitle)")
                    }.padding(16).opacity(binding.enabled ? 1 : 0.5)
                    Divider().padding(.leading, 68)
                }
            }.background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 10) {
                Text("A few ideas to get you started").font(.system(size: 13, weight: .semibold))
                Text("Caps + 1 to open your browser. Caps + 2 to show or hide Notes. Caps + Space to run a Shortcut you’ve made.")
                    .font(.system(size: 12)).foregroundStyle(secondaryText).lineSpacing(4)
                Text("Unassigned chords pass through as Control + Option + Shift + Command, so you can use them in other apps too.")
                    .font(.system(size: 11)).foregroundStyle(secondaryText).lineSpacing(3)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(accent.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var preferencesPage: some View {
        VStack(alignment: .leading, spacing: 24) {
            preferenceSection("PERMISSIONS") {
                permissionRow("Accessibility", detail: "Move, resize, and focus your windows.", allowed: state.accessibility, action: state.requestAccessibility)
                Divider()
                permissionRow("Keyboard access", detail: state.keyboardPermissionDetail, allowed: state.keyboardAccess,
                              allowedLabel: "Available", action: state.accessibility ? state.requestInputMonitoring : state.requestAccessibility)
                Divider()
                HStack { Text("Permissions stay on your Mac.").font(.system(size: 11)).foregroundStyle(secondaryText); Spacer(); Button("Recheck permissions", action: state.recheck).controlSize(.small) }.padding(16)
                if !state.permissionsReady {
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        Text("If the switches are already on").font(.system(size: 12, weight: .semibold))
                        Text("The entry may belong to an older copy. In Privacy & Security, remove HyperSpace with −, add this app with +, then restart HyperSpace. Accessibility is called Device Control and Data Access on newer macOS. Builds using the same persistent signing certificate keep the same app identity.")
                            .font(.system(size: 11)).foregroundStyle(secondaryText).lineSpacing(3)
                        HStack {
                            Button("Show current app in Finder", action: state.revealApplication)
                            Button("Restart HyperSpace", action: state.relaunch)
                        }.controlSize(.small)
                    }.padding(16)
                }
            }
            preferenceSection("WINDOW SPACING") {
                VStack(alignment: .leading, spacing: 18) {
                    HStack { Text("Window gap"); Spacer(); Text("\(Int(state.configuration.gap)) pt").monospacedDigit().foregroundStyle(secondaryText) }.font(.system(size: 12))
                    Slider(value: Binding(get: { state.configuration.gap }, set: { state.updateAppearance(gap: $0) }), in: 0...40, step: 1).accessibilityLabel("Window gap")
                    Divider()
                    HStack { Text("Almost Full size"); Spacer(); Text("\(Int((state.configuration.almostFullScale * 100).rounded()))% of desktop").monospacedDigit().foregroundStyle(secondaryText) }.font(.system(size: 12))
                    Slider(value: Binding(get: { state.configuration.almostFullScale }, set: { state.updateAppearance(scale: $0) }), in: 0.6...0.98, step: 0.01).accessibilityLabel("Almost Full size")
                    Text("A centered window with the same percentage of desktop width and height.").font(.system(size: 11)).foregroundStyle(secondaryText)
                }.padding(18)
            }
            preferenceSection("GENERAL") {
                Toggle("Launch at login", isOn: Binding(get: { state.loginEnabled }, set: { state.setLogin($0) })).toggleStyle(.switch).controlSize(.small).font(.system(size: 12)).padding(16)
                Divider()
                HStack {
                    Button("Import settings…", action: state.importSettings)
                    Button("Export settings…", action: state.exportSettings)
                    Spacer()
                    Button("Restore defaults…") { showReset = true }
                }.controlSize(.small).padding(16)
            }
            Text("HyperSpace lives in your menu bar. Pausing or quitting restores Caps Lock. F18 is reserved while Hyper is enabled. Secure input fields may temporarily block keyboard hooks; release Caps Lock before leaving them.")
                .font(.system(size: 11)).foregroundStyle(secondaryText).lineSpacing(3)
        }
    }

    private func permissionRow(_ title: String, detail: String, allowed: Bool, allowedLabel: String = "Allowed", action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: allowed ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(allowed ? Color.green : Color.orange).font(.system(size: 19))
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.system(size: 12, weight: .medium)); Text(detail).font(.system(size: 11)).foregroundStyle(secondaryText) }
            Spacer()
            if allowed { Text(allowedLabel).font(.system(size: 11)).foregroundStyle(.green) }
            else { Button("Allow…", action: action).controlSize(.small) }
        }.padding(16)
    }
    private func preferenceSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 10, weight: .semibold)).tracking(1.3).foregroundStyle(secondaryText)
            VStack(spacing: 0, content: content).background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        }
    }
    private func newBinding(_ kind: ActionKind) {
        let used = Set(state.configuration.bindings.filter(\.enabled).map(\.keyCode))
        let code = ([UInt16(18), 19, 20, 21, 23, 22, 26, 28, 25, 29, 49] + Array(UInt16(0)...UInt16(127))).first { !used.contains($0) && KeyboardKey.isRecordable($0) } ?? 18
        let numberLabels: [UInt16: String] = [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0"]
        editing = KeyBinding(keyCode: code, keyLabel: numberLabels[code] ?? KeyboardKey.label(code: code, characters: nil), action: kind)
    }
}

struct Keycap: View {
    var label: String
    var compact = true
    var body: some View {
        Text(label).font(.system(size: compact ? 10 : 17, weight: .medium, design: .monospaced))
            .padding(.horizontal, compact ? 7 : 10).padding(.vertical, compact ? 4 : 6)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.12), lineWidth: 1))
            .fixedSize()
    }
}

struct LayoutPreview: View {
    var action: ActionKind
    var body: some View {
        GeometryReader { geo in
            let rect = CGRect(x: 4, y: 7, width: geo.size.width - 8, height: geo.size.height - 11)
            let box = WindowGeometry.frame(for: action, visible: rect, current: CGRect(x: 0, y: 0, width: rect.width * 0.55, height: rect.height * 0.65), gap: 2, scale: 0.8)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 5).fill(.primary.opacity(0.035))
                RoundedRectangle(cornerRadius: 5).strokeBorder(.primary.opacity(0.16), lineWidth: 1)
                Rectangle().fill(.primary.opacity(0.1)).frame(height: 1).offset(y: 6)
                if [.minimize, .restore, .nextDisplay].contains(action) {
                    Image(systemName: action.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(accent).frame(width: geo.size.width, height: geo.size.height - 6).offset(y: 6)
                } else {
                    RoundedRectangle(cornerRadius: 2).fill(accent.opacity(0.8)).frame(width: max(1, box.width), height: max(1, box.height)).offset(x: box.minX, y: box.minY)
                }
            }
        }.accessibilityHidden(true)
    }
}

struct BindingEditor: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @ViewState private var binding: KeyBinding
    @ViewState private var capturing = false
    @ViewState private var error: String?
    init(state: AppState, initial: KeyBinding) { self.state = state; _binding = ViewState(initialValue: initial) }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Make it your own").font(.system(size: 22, weight: .semibold))
                    Text("Hold Caps Lock, then press your chosen key.").font(.system(size: 12)).foregroundStyle(secondaryText)
                }
                Spacer()
                Image(systemName: "command").font(.system(size: 29)).foregroundStyle(accent.opacity(0.5))
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("KEY BINDING").font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(secondaryText)
                HStack(spacing: 10) {
                    Keycap(label: "Caps", compact: false)
                    Text("+").foregroundStyle(secondaryText)
                    if capturing {
                        Text("Press a key…").font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
                        KeyCaptureView { code, label in
                            binding.keyCode = code; binding.keyLabel = label
                            capturing = false; state.recording = false; error = nil
                        }.frame(width: 1, height: 1)
                    } else { Keycap(label: binding.keyLabel, compact: false) }
                    Spacer()
                    Button(capturing ? "Cancel recording" : "Record key") { capturing.toggle(); state.recording = capturing }
                }
                Text(capturing ? "Press the key by itself, without holding Caps Lock. Escape can be recorded too." : "Letters, numbers, arrows, Space, Tab, and function keys all work.")
                    .font(.system(size: 11)).foregroundStyle(secondaryText)
            }.padding(18).background(accent.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 10) {
                Text("ACTION").font(.system(size: 10, weight: .semibold)).tracking(1).foregroundStyle(secondaryText)
                Picker("Action", selection: $binding.action) {
                    Section("Window layouts") { ForEach(ActionKind.windowActions) { Text($0.title).tag($0) } }
                    Section("Apps & shortcuts") { ForEach(ActionKind.otherActions) { Text($0.title).tag($0) } }
                }.labelsHidden()
                if binding.action.usesApp {
                    HStack {
                        Text(binding.target.isEmpty ? "Choose an application" : binding.targetName).font(.system(size: 12)).lineLimit(1)
                        Spacer()
                        Button("Choose app…", action: chooseApp)
                    }.padding(12).background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                }
                if binding.action == .appleShortcut {
                    TextField("Exact name in the Shortcuts app", text: $binding.target).textFieldStyle(.roundedBorder)
                    Text("The Shortcut must already exist in Apple’s Shortcuts app.").font(.system(size: 11)).foregroundStyle(secondaryText)
                }
            }
            Toggle("Enable this binding", isOn: $binding.enabled).font(.system(size: 12))
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            Divider()
            HStack {
                if state.configuration.bindings.contains(where: { $0.id == binding.id }) {
                    Button("Remove", role: .destructive) { state.delete(binding); dismiss() }
                }
                Button("Try action") { state.test(binding) }
                    .disabled(capturing || (binding.action.needsTarget && binding.target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                    .help("Run this action on the last focused app")
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save binding", action: save).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(capturing)
            }
        }.padding(28).frame(width: 460).tint(accent)
            .onDisappear { state.recording = false }
            .onChange(of: binding.action) { _ in binding.target = ""; binding.targetName = ""; error = nil }
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        binding.target = url.path
        binding.targetName = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }
    private func save() {
        binding.target = binding.target.trimmingCharacters(in: .whitespacesAndNewlines)
        if binding.action == .appleShortcut { binding.targetName = binding.target }
        do { try state.save(binding); dismiss() }
        catch { self.error = error.localizedDescription }
    }
}

private struct KeyCaptureView: NSViewRepresentable {
    var onKey: (UInt16, String) -> Void
    func makeNSView(context: Context) -> CaptureNSView {
        let view = CaptureNSView(); view.onKey = onKey
        DispatchQueue.main.async { view.window?.makeFirstResponder(view) }
        return view
    }
    func updateNSView(_ nsView: CaptureNSView, context: Context) { nsView.onKey = onKey }
}

private final class CaptureNSView: NSView {
    var onKey: ((UInt16, String) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self { keyDown(with: event); return true }
        return false
    }
    override func keyDown(with event: NSEvent) {
        guard KeyboardKey.isRecordable(event.keyCode) else { NSSound.beep(); return }
        onKey?(event.keyCode, KeyboardKey.label(code: event.keyCode, characters: event.charactersIgnoringModifiers))
    }
}
