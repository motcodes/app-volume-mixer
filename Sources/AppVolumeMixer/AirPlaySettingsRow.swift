import AppKit
import SwiftUI

/// Output row for AirPlay receivers (other Macs, Apple TVs, HomePods). Apps can't list or select them:
/// the discovery API withholds them without an Apple-only entitlement, and AVRoutePickerView only routes
/// an AVPlayer. So this opens the Sound settings output list, which does switch the system output; the
/// chosen receiver then appears in our Output list like any other device.
struct AirPlaySettingsRow: View {
    var body: some View {
        Button {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?output")!)
        } label: {
            HStack(spacing: 10) {
                IconCircle(systemName: "airplayaudio", isSelected: false)
                Text("AirPlay Devices…")
                    .font(.system(size: 13))
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.forward.app")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(MenuRowButtonStyle())
        .help("Choose an AirPlay receiver in Sound settings")
        .accessibilityLabel("Open Sound settings to choose an AirPlay device")
    }
}
