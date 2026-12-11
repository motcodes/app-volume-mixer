import AppKit
import MixerCore
import SwiftUI
import UniformTypeIdentifiers

/// Settings window: launch at login, updates, and the apps that always appear in the mixer while running.
struct SettingsView: View {
    let model: MixerModel
    @Bindable var updater: Updater

    var body: some View {
        Form {
            Section {
                Toggle("Launch at Login", isOn: Binding(get: { model.launchAtLogin },
                                                        set: { model.setLaunchAtLogin($0) }))
                if let error = model.loginError {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
                Toggle("Download and install updates automatically", isOn: $updater.installsAutomatically)
                    .disabled(!updater.checksAutomatically)
                HStack {
                    Text(updater.versionDescription)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Check for Updates…") { updater.checkForUpdates() }
                }
            }

            Section {
                if model.snapshot.pinned.isEmpty {
                    Text("No apps. Add one to keep it in the mixer while it’s open.")
                        .foregroundStyle(.secondary)
                }
                ForEach(model.snapshot.pinned) { entry in
                    PinnedAppRow(entry: entry, model: model)
                }
            } header: {
                HStack {
                    Text("Always Show")
                    Spacer()
                    addMenu
                }
            } footer: {
                Text("These apps stay in the mixer while they’re open, even when they’re silent. Their volume applies as soon as they play sound.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .frame(minHeight: 420, idealHeight: 600)
    }

    private var addMenu: some View {
        Menu {
            let pinned = Set(model.snapshot.pinned.map(\.id))
            let running = NSWorkspace.shared.runningApplications
                .filter { $0.activationPolicy == .regular && $0.bundleIdentifier.map { !pinned.contains($0) } ?? false }
                .filter { $0.processIdentifier != getpid() }
                .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
            Section("Open Apps") {
                ForEach(running, id: \.processIdentifier) { app in
                    Button(app.localizedName ?? app.bundleIdentifier ?? "App") {
                        if let id = app.bundleIdentifier { model.addPinnedApp(bundleID: id, name: app.localizedName ?? id) }
                    }
                }
            }
            Divider()
            Button("Choose from Applications…", action: chooseApp)
        } label: {
            Label("Add App", systemImage: "plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier else { continue }
            model.addPinnedApp(bundleID: id, name: ProcessScanner.appName(at: url))
        }
    }
}

/// One pinned app: icon, name, on/off switch, remove button, and its volume slider.
private struct PinnedAppRow: View {
    let entry: MixerEngine.PinnedEntry
    let model: MixerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                icon
                Text(entry.app.name)
                    .lineLimit(1)
                Spacer()
                Toggle("Show \(entry.app.name)", isOn: Binding(get: { entry.app.isEnabled },
                                                              set: { model.setPinnedApp(entry.id, enabled: $0) }))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Button {
                    model.removePinnedApp(entry.id)
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove \(entry.app.name)")
                .accessibilityLabel("Remove \(entry.app.name)")
            }
            VolumeSlider(label: entry.app.name, setting: entry.setting) { model.setChannel(entry.id, $0) }
                .padding(.leading, 34)
                .opacity(entry.app.isEnabled ? 1 : 0.5)
        }
        .padding(.vertical, 2)
    }

    private var icon: some View {
        Group {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: entry.id) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
