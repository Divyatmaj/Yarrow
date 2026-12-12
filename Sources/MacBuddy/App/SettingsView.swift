import SwiftUI

struct SettingsView: View {
    @Environment(MonitorModel.self) private var monitor
    @State private var gentle = Prefs.gentleScanning
    @State private var notify = Prefs.notificationsEnabled
    @State private var interval = Prefs.sampleInterval

    var body: some View {
        Form {
            Section("Scanning") {
                Toggle("Gentle scanning (use low-power cores only)", isOn: $gentle)
                    .onChange(of: gentle) { Prefs.gentleScanning = gentle }
                Text("Scans take a little longer but never heat up your Mac.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Health monitor") {
                Toggle("Notify me when my Mac gets hot, freezes or slows down", isOn: $notify)
                    .onChange(of: notify) { Prefs.notificationsEnabled = notify }
                Picker("Check every", selection: $interval) {
                    Text("3 seconds").tag(3.0); Text("5 seconds").tag(5.0); Text("10 seconds").tag(10.0); Text("30 seconds").tag(30.0)
                }
                .onChange(of: interval) { Prefs.sampleInterval = interval; monitor.restartSampler() }
                Text("Each check takes a few milliseconds. Longer intervals use even less energy.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Data") {
                Button("Show Mac Buddy's data folder") { FileActions.reveal(Prefs.supportDirectory) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding()
    }
}
