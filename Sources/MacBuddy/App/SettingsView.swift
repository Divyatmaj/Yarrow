import SwiftUI

struct SettingsView: View {
    @Environment(MonitorModel.self) private var monitor
    @Environment(AppStore.self) private var store
    @ViewState private var atLogin = LoginItem.isEnabled
    @ViewState private var loginError: String?
    @ViewState private var gentle = Prefs.gentleScanning
    @ViewState private var notify = Prefs.notificationsEnabled
    @ViewState private var interval = Prefs.sampleInterval

    var body: some View {
        Form {
            Section("General") {
                Toggle("Open Yarrow when I log in", isOn: $atLogin)
                    .onChange(of: atLogin) { loginError = LoginItem.set(atLogin); atLogin = LoginItem.isEnabled }
                if let loginError { Notice(kind: .warning, text: loginError).font(.caption) }
                Toggle("Show CPU usage next to the menu bar icon", isOn: Binding(
                    get: { store.showCPUInMenuBar },
                    set: { store.showCPUInMenuBar = $0; Prefs.menuBarShowsCPU = $0 }))
                LabeledContent("Open Yarrow from anywhere", value: HotKey.display)
                Text("At login Yarrow starts quietly in the menu bar. Closing the window keeps it there.").font(.caption).foregroundStyle(.secondary)
            }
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
            UpdateSettings()
            Section("Data") {
                Button("Show Yarrow's data folder") { FileActions.reveal(Prefs.supportDirectory) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .padding()
    }
}
