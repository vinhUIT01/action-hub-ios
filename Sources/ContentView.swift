import SwiftUI

struct ContentView: View {
    @EnvironmentObject var hub: HubClient
    @State private var hubURL = HubClient.shared.hubURL
    @State private var deviceName = HubClient.shared.deviceName
    @State private var token = ""
    @State private var saved = Keychain.hasToken

    private let kinds = ["approval", "manual", "decision", "test", "info"]
    private let levels = ["loud", "sound", "silent", "off"]
    private let levelLabels = ["loud": "Kêu to", "sound": "Có tiếng", "silent": "Lặng lẽ", "off": "Tắt"]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Trạng thái")) {
                    HStack {
                        Circle().fill(hub.connected ? Color.green : Color.red)
                            .frame(width: 10, height: 10)
                        Text(hub.status)
                    }
                    if !hub.lastAlert.isEmpty {
                        Text(hub.lastAlert).font(.footnote).foregroundColor(.secondary)
                    }
                }
                Section(header: Text("Hub")) {
                    TextField("Hub URL (https://…workers.dev)", text: $hubURL)
                        .autocapitalization(.none).disableAutocorrection(true)
                        .keyboardType(.URL)
                    TextField("Tên thiết bị", text: $deviceName)
                    SecureField(saved ? "Đã lưu APP_TOKEN (\((Keychain.load() ?? "").trimmingCharacters(in: .whitespacesAndNewlines).count) ký tự)"
                                      : "APP_TOKEN (64 ký tự A-Z a-z 0-9 - _)", text: $token)
                    Button("Lưu cấu hình") {
                        hub.hubURL = hubURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        hub.deviceName = deviceName
                        if !token.isEmpty {
                            Keychain.save(token.trimmingCharacters(in: .whitespacesAndNewlines))
                            token = ""
                            saved = true
                        }
                        hub.restart()
                    }
                }
                Section(header: Text("Mức thông báo theo loại")) {
                    ForEach(kinds, id: \.self) { kind in
                        LevelRow(kind: kind, levels: levels, labels: levelLabels)
                    }
                }
                Section(footer: Text("App giữ websocket nền bằng audio im lặng (TrollStore). Info/test mặc định lặng lẽ: vào khay thông báo, không tiếng.")) {
                    Button("Gửi thông báo thử (local)") {
                        Notify.post(kind: "test", message: "Thử thông báo local",
                                    id: "local-\(Date().timeIntervalSince1970)")
                    }
                }
            }
            .navigationTitle("ACTION Hub")
        }
    }
}

private struct LevelRow: View {
    let kind: String
    let levels: [String]
    let labels: [String: String]
    @State private var level: String

    init(kind: String, levels: [String], labels: [String: String]) {
        self.kind = kind
        self.levels = levels
        self.labels = labels
        _level = State(initialValue: UserDefaults.standard.string(forKey: "level_\(kind)")
                       ?? Notify.defaultLevel(kind))
    }

    var body: some View {
        Picker(kind, selection: $level) {
            ForEach(levels, id: \.self) { Text(labels[$0] ?? $0).tag($0) }
        }
        .onChange(of: level) { UserDefaults.standard.set($0, forKey: "level_\(kind)") }
    }
}
