import MixerCore
import SwiftUI

/// Control Center Sound slider: mute speaker, the native slider (primary-colour fill, so white on the dark
/// panel; thumb only while hovered or dragged), loud speaker. Keeps its own state while dragging so late
/// snapshot echoes never pull the thumb back.
struct VolumeSlider: View {
    /// Who this controls, for VoiceOver and tooltips (e.g. "Spotify", "All Apps").
    let label: String
    let setting: ChannelSetting
    let onChange: (ChannelSetting) -> Void

    @State private var volume: Float
    @State private var muted: Bool
    @State private var isEditing = false
    @State private var hovering = false

    init(label: String, setting: ChannelSetting, onChange: @escaping (ChannelSetting) -> Void) {
        self.label = label
        self.setting = setting
        self.onChange = onChange
        _volume = State(initialValue: setting.volume)
        _muted = State(initialValue: setting.muted)
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                muted.toggle()
                send()
            } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .help(muted ? "Unmute \(label)" : "Mute \(label)")
            .accessibilityLabel(muted ? "Unmute \(label)" : "Mute \(label)")

            Slider(value: $volume, in: 0...1) { editing in
                isEditing = editing
                if !editing { send() }
            }
            .labelsHidden()
            .tint(.primary)
            .sliderThumbVisibility(hovering || isEditing ? .visible : .hidden)
            .opacity(muted ? 0.45 : 1)
            .onHover { hovering = $0 }
            .animation(.smooth(duration: 0.15), value: hovering || isEditing)
            .help("\(label): \(muted ? "Muted" : "\(Int((volume * 100).rounded()))%")")
            .accessibilityLabel("\(label) volume")
            .onChange(of: volume) {
                // Sync from the snapshot sets volume == setting.volume; anything else came from the user.
                guard volume != setting.volume else { return }
                if muted { muted = false }
                send()
            }

            Image(systemName: "speaker.wave.3.fill")
                .foregroundStyle(.primary)
                .frame(width: 22)
                .accessibilityHidden(true)
        }
        .font(.system(size: 15, weight: .medium))
        .onChange(of: setting) {
            guard !isEditing else { return }
            if setting.volume != volume { volume = setting.volume }
            if setting.muted != muted { muted = setting.muted }
        }
    }

    private func send() {
        let next = ChannelSetting(volume: volume, muted: muted)
        if next != setting { onChange(next) }
    }
}
