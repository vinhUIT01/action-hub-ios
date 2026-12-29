import SwiftUI

private let accent = Color(red: 0.15, green: 0.44, blue: 0.89)
private let locale = Locale(identifier: "vi_VN")

private enum Stamp {
    static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = locale
        f.timeZone = .autoupdatingCurrent
        f.dateFormat = format
        return f
    }
    static let time = formatter("HH:mm:ss")
    static let event = formatter("dd/MM · HH:mm:ss")
    static let day = formatter("dd/MM/yyyy")
    static let relative: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.locale = locale
        return f
    }()

    static func title(_ date: Date) -> String {
        let prefix = Calendar.current.isDateInToday(date) ? "Hôm nay · " :
                     Calendar.current.isDateInYesterday(date) ? "Hôm qua · " : ""
        return prefix + day.string(from: date)
    }
}

private struct KindStyle {
    let name: String
    let icon: String
    let color: Color

    static func style(_ kind: String) -> KindStyle {
        switch kind {
        case "approval": return .init(name: "Phê duyệt", icon: "checkmark.seal.fill", color: .red)
        case "manual": return .init(name: "Thao tác", icon: "hand.tap.fill", color: .orange)
        case "decision": return .init(name: "Lựa chọn", icon: "arrow.triangle.branch", color: .purple)
        case "test": return .init(name: "Kiểm thử", icon: "bell.badge.fill", color: .teal)
        default: return .init(name: "Thông tin", icon: "info.circle.fill", color: .blue)
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var hub: HubClient
    @State private var settings = false

    var body: some View {
        NavigationView {
            ScrollView {
                TimelineView(.periodic(from: .now, by: hub.connection.retryAt == nil ? 15 : 1)) { tick in
                    LazyVStack(alignment: .leading, spacing: 12) {
                        StatusCard(state: hub.connection, hint: hub.hint,
                                   lastAlert: hub.inbox.lastAlert, now: tick.date)
                        HStack {
                            Text("Thông báo").font(.title3.bold())
                            Text("\(hub.inbox.unread)").font(.caption.bold())
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .foregroundColor(.white).background(accent, in: Capsule())
                                .accessibilityLabel("\(hub.inbox.unread) chưa đọc")
                            Spacer()
                            if hub.inbox.unread > 0 {
                                Button("Đọc tất cả") { hub.inbox.markRead() }.font(.subheadline)
                            }
                        }.padding(.top, 10)
                        if hub.inbox.rows.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "tray").font(.largeTitle).foregroundColor(.secondary)
                                Text("Chưa có thông báo").font(.headline)
                                Button("Thử trên thiết bị này") { hub.test() }.buttonStyle(.bordered)
                            }.frame(maxWidth: .infinity).padding(.vertical, 30)
                        }
                        ForEach(hub.inbox.days(), id: \.self) { day in
                            Text(Stamp.title(day)).font(.subheadline.weight(.medium)).foregroundColor(.secondary)
                            ForEach(hub.inbox.rows.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }) { row in
                                Button { hub.inbox.markRead(row.id) } label: {
                                    AlertCard(row: row, now: tick.date)
                                }
                                .buttonStyle(.plain)
                                .accessibilityValue(row.isRead ? "Đã đọc" : "Chưa đọc")
                            }
                        }
                    }
                }.padding(.horizontal).padding(.vertical, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Action Hub")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { settings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Cài đặt")
                        .disabled(!hub.allowsSettings)
                }
            }
            .sheet(isPresented: $settings) { SettingsView() }
        }
        .navigationViewStyle(.stack)
        .tint(accent)
        .environment(\.locale, locale)
    }
}

private struct StatusCard: View {
    let state: Connection
    let hint: String
    let lastAlert: Date?
    let now: Date

    private var light: Color {
        switch state.phase {
        case .online: return .mint
        case .offline: return state.retryAt == nil ? .pink : .orange
        default: return .yellow
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Circle().fill(light).frame(width: 10, height: 10)
                    .padding(5).background(light.opacity(0.18), in: Circle())
                Text(state.phase.rawValue).font(.title3.bold())
                Spacer()
                Image(systemName: "waveform.path.ecg").font(.title2).foregroundColor(light)
            }
            if let retry = state.retryAt {
                Text("Kết nối lại sau \(max(0, Int(ceil(retry.timeIntervalSince(now))))) giây")
                    .font(.subheadline.weight(.medium))
            }
            if !hint.isEmpty { Text(hint).font(.subheadline) }
            Divider().overlay(Color.white.opacity(0.25))
            metric("Kết nối gần nhất", state.lastConnected.map { Stamp.event.string(from: $0) } ?? "—")
            metric("Thông báo từ Hub", lastAlert.map { Stamp.event.string(from: $0) } ?? "—")
            metric("Số lần kết nối lại", String(state.retries))
            metric("Độ trễ ACK", state.ackMilliseconds.map { "\($0) ms" } ?? "—")
        }
        .foregroundColor(.white)
        .padding(18)
        .background(LinearGradient(colors: [Color(red: 0.08, green: 0.15, blue: 0.29),
                                             Color(red: 0.10, green: 0.26, blue: 0.44)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 21, style: .continuous))
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundColor(.white.opacity(0.8))
            Spacer()
            Text(value).fontWeight(.semibold).monospacedDigit().multilineTextAlignment(.trailing)
        }.font(.subheadline)
    }
}

private struct AlertCard: View {
    let row: HubAlert
    let now: Date

    var body: some View {
        let style = KindStyle.style(row.kind)
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(style.name, systemImage: style.icon)
                    .font(.caption.bold()).foregroundColor(style.color)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(style.color.opacity(0.11), in: Capsule())
                Spacer()
                Text(Stamp.time.string(from: row.date)).font(.subheadline.monospacedDigit())
                if !row.isRead { Circle().fill(accent).frame(width: 8, height: 8) }
            }
            Text(row.title)
                .fontWeight(row.isRead ? .regular : .semibold)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Text(Stamp.relative.localizedString(for: row.date, relativeTo: now))
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(15)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
    }
}

private struct SettingsView: View {
    @EnvironmentObject var hub: HubClient
    @Environment(\.dismiss) private var dismiss
    @State private var hubURL = HubClient.shared.hubURL
    @State private var deviceName = HubClient.shared.deviceName
    @State private var token = ""
    @State private var error = ""
    @State private var confirmReuse = false
    private let saved = Keychain.hasToken

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("Kết nối WebSocket")) {
                    TextField("Địa chỉ Hub (https://…)", text: $hubURL)
                        .autocapitalization(.none).disableAutocorrection(true).keyboardType(.URL)
                    TextField("Tên thiết bị", text: $deviceName)
                    SecureField(saved ? "Đã lưu APP_TOKEN · Để trống để giữ" : "APP_TOKEN", text: $token)
                        .autocapitalization(.none).disableAutocorrection(true)
                    if !error.isEmpty { Text(error).font(.footnote).foregroundColor(.red) }
                    Button("Lưu và kết nối") { save() }
                        .alert("Dùng lại token đã lưu?", isPresented: $confirmReuse) {
                            Button("Hủy", role: .cancel) {}
                            Button("Dùng lại") { save(confirmed: true) }
                        } message: {
                            Text("Hub mới sẽ nhận token hiện tại khi kết nối. Chỉ tiếp tục nếu bạn tin cậy địa chỉ này.")
                        }
                }
                Section(header: Text("Mức thông báo"), footer: Text("Thay đổi mức có hiệu lực ngay. Chế độ tắt vẫn lưu lịch sử trên máy.")) {
                    ForEach(["approval", "manual", "decision", "info", "test"], id: \.self) { kind in
                        LevelRow(kind: kind, levels: ["loud", "sound", "silent", "off"],
                                 labels: ["loud": "Kêu to", "sound": "Có tiếng", "silent": "Im lặng", "off": "Tắt"])
                    }
                }
                Section(footer: Text("Lưu tối đa 200 thông báo trên thiết bị. Thử cục bộ không gửi dữ liệu đến Hub.")) {
                    Button("Thử thông báo trên thiết bị") { hub.test(); dismiss() }
                }
            }
            .navigationTitle("Cài đặt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Đóng") { dismiss() } }
        }.navigationViewStyle(.stack)
    }

    private func save(confirmed: Bool = false) {
        let url = hubURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ConfigStore.socketURL(url) != nil else {
            error = "Dùng địa chỉ HTTPS không kèm thông tin đăng nhập, truy vấn hoặc dấu #."
            return
        }
        if secret.isEmpty {
            guard Keychain.hasToken else {
                error = "Kiểm tra APP_TOKEN và quyền truy cập Keychain."
                return
            }
            if !confirmed && ConfigStore.socketURL(url) != ConfigStore.socketURL(hub.hubURL) {
                confirmReuse = true
                return
            }
        } else if !Keychain.save(secret) {
            error = "Kiểm tra APP_TOKEN và quyền lưu vào Keychain."
            return
        }
        hub.hubURL = url
        hub.deviceName = deviceName
        token = ""
        guard hub.restart() else {
            error = "Đã lưu trên thiết bị nhưng chưa thể cập nhật bản sao lưu bên ngoài."
            return
        }
        dismiss()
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
        Picker(KindStyle.style(kind).name, selection: $level) {
            ForEach(levels, id: \.self) { Text(labels[$0] ?? $0).tag($0) }
        }
        .onChange(of: level) { UserDefaults.standard.set($0, forKey: "level_\(kind)") }
    }
}
