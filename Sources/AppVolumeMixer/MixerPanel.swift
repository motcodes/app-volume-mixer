import AppKit
import CoreAudio
import MixerCore
import SwiftUI

/// Menu bar panel built from Control Center–style Liquid Glass modules.
struct MixerPanel: View {
    let model: MixerModel

    @State private var showOutputs = false

    private var snapshot: MixerEngine.Snapshot { model.snapshot }

    var body: some View {
        // Spacing 0: each module stays its own glass card instead of morphing into its neighbours.
        GlassEffectContainer(spacing: 0) {
            VStack(spacing: 10) {
                statusCallout

                if snapshot.status == .running {
                    GlassModule(title: "All Apps") {
                        HStack(spacing: 12) {
                            VolumeSlider(label: "All Apps", setting: snapshot.master) { model.setMaster($0) }
                            outputButton
                        }
                    }

                    if showOutputs, !snapshot.outputDevices.isEmpty {
                        outputModule
                    }

                    appsModule
                }

                footer
            }
            .padding(10)
        }
        .frame(width: 340)
        // White content on clear glass, like Control Center modules over the wallpaper.
        .environment(\.colorScheme, .dark)
        .animation(.smooth(duration: 0.25), value: showOutputs)
        .animation(.smooth(duration: 0.25), value: snapshot.channels.map(\.id))
    }

    // MARK: Modules

    private var outputButton: some View {
        Button {
            showOutputs.toggle()
        } label: {
            // Control Center's AirPlay button: white disc, accent glyph.
            Image(systemName: "airplayaudio")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(showOutputs ? Color.white : Color.accentColor)
                .frame(width: 36, height: 36)
                .background(Circle().fill(showOutputs ? Color.accentColor : Color.white))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("Output")
        .accessibilityLabel(showOutputs ? "Hide output devices" : "Show output devices")
    }

    private var outputModule: some View {
        GlassModule(title: "Output") {
            VStack(spacing: 2) {
                ForEach(snapshot.outputDevices) { device in
                    let selected = device.uid == snapshot.defaultOutputUID
                    Button {
                        model.setOutputDevice(uid: device.uid)
                    } label: {
                        HStack(spacing: 10) {
                            IconCircle(systemName: Self.symbol(for: device), isSelected: selected)
                            Text(device.name)
                                .font(.system(size: 13))
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(MenuRowButtonStyle())
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                // AirPlay receivers aren't Core Audio devices until chosen, and apps can't list them.
                AirPlaySettingsRow()
            }
            .padding(.horizontal, -6)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
    }

    private var appsModule: some View {
        GlassModule(title: "Apps") {
            if snapshot.channels.isEmpty {
                Text("No apps are playing audio.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 14) {
                    ForEach(snapshot.channels) { channel in
                        appRow(channel)
                    }
                }
            }
        }
    }

    private func appRow(_ channel: MixerEngine.Channel) -> some View {
        HStack(spacing: 10) {
            appIcon(pid: channel.appPID)
                .opacity(channel.isPlaying ? 1 : 0.4)
                .help(channel.isPlaying ? channel.name : "\(channel.name) (not playing)")
                .accessibilityLabel(channel.name)
            VolumeSlider(label: channel.name, setting: channel.setting) { model.setChannel(channel.id, $0) }
        }
        .transition(.opacity)
    }

    private func appIcon(pid: pid_t) -> some View {
        Group {
            if let icon = NSRunningApplication(processIdentifier: pid)?.icon {
                Image(nsImage: icon).resizable()
            } else {
                Image(systemName: "app.dashed").resizable().foregroundStyle(.secondary)
            }
        }
        .aspectRatio(contentMode: .fit)
        .frame(width: 26, height: 26)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle("Launch at Login", isOn: Binding(get: { model.launchAtLogin },
                                                        set: { model.setLaunchAtLogin($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 12))
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .keyboardShortcut("q")
            }
            if let error = model.loginError {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .moduleGlass()
    }

    // MARK: Status

    @ViewBuilder
    private var statusCallout: some View {
        switch snapshot.status {
        case .needsPermission:
            callout(symbol: "hand.raised.fill", title: "Audio Access Needed",
                    message: "App Volume Mixer re-plays each app’s audio at the volume you set. Nothing is recorded.",
                    action: ("Allow Access…", { model.requestPermission() }))
        case .denied:
            callout(symbol: "hand.raised.slash.fill", title: "Audio Access Off",
                    message: "Turn on App Volume Mixer in Privacy & Security › Screen & System Audio Recording, then relaunch it.",
                    action: ("Open System Settings…", {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
                    }))
        case .noOutputDevice:
            callout(symbol: "speaker.slash.fill", title: "No Output Device",
                    message: "Connect speakers or headphones to adjust app volumes.", action: nil)
        case .running:
            EmptyView()
        }
    }

    private func callout(symbol: String, title: String, message: String,
                         action: (String, () -> Void)?) -> some View {
        GlassModule {
            HStack(alignment: .top, spacing: 10) {
                IconCircle(systemName: symbol, isSelected: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let action {
                        Button(action.0, action: action.1)
                            .buttonStyle(.glassProminent)
                            .controlSize(.small)
                            .padding(.top, 4)
                    }
                }
            }
        }
    }

    /// SF Symbol for an output device, following Control Center's choices.
    private static func symbol(for device: OutputDevice) -> String {
        let name = device.name.lowercased()
        switch device.transportType {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            if name.contains("airpods max") { return "airpodsmax" }
            if name.contains("airpods pro") { return "airpodspro" }
            if name.contains("airpods") { return "airpods" }
            return "headphones"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeHDMI:
            return "display"
        case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate:
            return "waveform"
        case kAudioDeviceTransportTypeBuiltIn:
            return name.contains("headphone") ? "headphones" : "laptopcomputer"
        default:
            return "hifispeaker.fill"
        }
    }
}
