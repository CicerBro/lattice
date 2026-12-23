import SwiftUI
import UserNotifications
import LatticeKit

@main
struct LatticeApp: App {
    @NSApplicationDelegateAdaptor(LatticeLifecycle.self) private var lifecycle
    @ViewState private var preferences = Preferences()
    @ViewState private var chat = Chat()
    init() {
        if ProcessInfo.processInfo.environment["APP_SNAPSHOT"] == nil {
            UNUserNotificationCenter.current().delegate = LocalAlerts.shared
        }
    }
    var body: some Scene {
        Window("Lattice", id: "main") {
            Root(chat: chat)
                .environment(preferences)
                .frame(minWidth: 840, minHeight: 600)
                .ignoresSafeArea()
                .task {
                    lifecycle.chat = chat
                    NSApp.appearance = preferences.theme.appearance
                    if ProcessInfo.processInfo.environment["APP_SNAPSHOT"] != nil {
                        await verify(chat, preferences)
                    } else if CommandLine.arguments.contains("--preview") {
                        if !chat.joined { chat.demo() }
                    } else { await chat.restore() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1220, height: 800)
        .commands {
            UpdateCommands()
            CommandGroup(before: .textEditing) {
                Button("Find a Room…") {
                    guard let model = lifecycle.chat, model.joined, !model.busy else { return }
                    model.switchingRooms = true
                }
                .keyboardShortcut("k", modifiers: .command)
            }
        }
        Settings { PreferencesView(preferences: preferences, chat: chat) }
    }
}

enum Ink {
    static func color(_ dark: Int, _ light: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
    static let rail = color(0x121214, 0xeff0f4)
    static let canvas = color(0x1a1a1e, 0xffffff)
    static let selected = color(0x2c2c30, 0xdcdfe9)
    static let box = color(0x222327, 0xf5f6fa)
    static let inactiveRoom = color(0x909098, 0x5c5e70)
    static let secondary = color(0xa6a7b0, 0x555769)
    static let accent = color(0xaba7ff, 0x554ac7)
    static let edge = Color.primary.opacity(0.08)
}

struct Mark: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            for x in [35.0, 58.0] {
                var bar = Path()
                bar.move(to: CGPoint(x: x, y: 76))
                bar.addLine(to: CGPoint(x: x+9, y: 24))
                context.stroke(bar, with: .color(.white.opacity(0.74)), style: .init(lineWidth: 10, lineCap: .round)) // grid: ok mark uses a 100-unit canvas
            }
            for y in [39.0, 61.0] {
                var bar = Path()
                bar.move(to: CGPoint(x: 24, y: y))
                bar.addLine(to: CGPoint(x: 78, y: y))
                context.stroke(bar, with: .color(.white), style: .init(lineWidth: 10, lineCap: .round)) // grid: ok mark uses a 100-unit canvas
            }
        }
        .background(LinearGradient(colors: [Color(red: 0.53, green: 0.51, blue: 1), .indigo],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

struct Root: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.appearsActive) private var active
    @Environment(Preferences.self) private var preferences
    @Bindable var chat: Chat
    var body: some View {
        VStack(spacing: 0) {
            if chat.joined {
                Workspace(chat: chat)
            } else {
                Login(chat: chat)
            }
        }
        .background(Ink.canvas)
        .tint(Ink.accent)
        .onAppear {
            LocalAlerts.shared.chat = chat
            LocalAlerts.shared.preferences = preferences
            LocalAlerts.shared.openWindow = openWindow
        }
        .onChange(of: active, initial: true) { _, value in LocalAlerts.shared.viewingChat = value }
        .onDisappear {
            LocalAlerts.shared.viewingChat = false
            Task { await chat.voice.leave() }
        }
        .overlay { if GridOverlay.enabled { GridOverlay() } }
        .sheet(isPresented: $chat.recoveryOpen) { Recovery(chat: chat) }
    }
}

struct Login: View {
    let chat: Chat
    @ViewState private var server = "https://matrix.org"
    @ViewState private var username = ""
    @ViewState private var password = ""
    var body: some View {
        VStack(spacing: 20) {
            Mark().frame(width: 60, height: 60)
            VStack(spacing: 8) {
                Text("Lattice").font(.system(size: 28, weight: .bold))
                Text(chat.hasSavedSession ? "Resume your Matrix session" : "Sign in with your Matrix account")
                    .foregroundStyle(Ink.secondary).font(.system(size: 15))
            }
            if chat.busy {
                ProgressView().controlSize(.small)
            } else {
                if !chat.hasSavedSession {
                    VStack(alignment: .leading, spacing: 12) {
                        field("Homeserver") { TextField("https://matrix.example.com", text: $server) }
                        field("Username or Matrix ID") { TextField("@you:example.com", text: $username) }
                        field("Password") { SecureField("Password", text: $password) }
                    }
                }
                if let notice = chat.notice {
                    Text(notice).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                }
                Button {
                    if chat.hasSavedSession { Task { await chat.restore() } }
                    else {
                        let secret = password
                        password = ""
                        Task { await chat.login(server, username.trimmingCharacters(in: .whitespaces), secret) }
                    }
                } label: {
                    Text(chat.hasSavedSession ? "Resume session" : "Sign in")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 40)
                        .background(Color.indigo, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain).keyboardShortcut(.defaultAction).gridProbe("submit", area: "form")
                .disabled(!chat.hasSavedSession && (username.isEmpty || password.isEmpty || server.isEmpty))
                Button("Explore local preview") { chat.demo() }
                    .buttonStyle(.plain).foregroundStyle(Ink.accent)
            }
        }
        .frame(width: 344).gridArea("form", inset: 0)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !chat.busy {
                RadialGradient(colors: [.indigo.opacity(0.16), Ink.canvas],
                               center: UnitPoint(x: 0.5, y: 0.15), startRadius: 0, endRadius: 460)
            }
        }
    }

    func field(_ title: String, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .medium))
            input().textFieldStyle(.plain).font(.system(size: 15)).padding(.horizontal, 12)
                .frame(height: 40).background(Ink.box, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.edge))
                .gridProbe(title, area: "form")
        }
    }
}

struct Recovery: View {
    let chat: Chat
    @Environment(\.dismiss) private var dismiss
    @ViewState private var key = ""
    @ViewState private var error = false
    @ViewState private var working = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Recover encrypted history").font(.title2.bold())
            Text("Use the recovery key from your existing Matrix session to restore backed-up message keys.")
                .fixedSize(horizontal: false, vertical: true)
            SecureField("Recovery key", text: $key)
            if error { Text("Couldn’t recover keys. Check your key and connection.").foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(working ? "Recovering…" : "Recover") {
                    guard let account = chat.account else { return }
                    working = true
                    error = false
                    Task {
                        defer { working = false; key = "" }
                        do {
                            try await account.recover(key.trimmingCharacters(in: .whitespacesAndNewlines))
                            guard chat.account === account else { return }
                            chat.active?.retryDecryption(chat.posts)
                            dismiss()
                        } catch { self.error = true }
                    }
                }.keyboardShortcut(.defaultAction).disabled(key.isEmpty)
            }.disabled(working)
        }.padding(24).frame(width: 416).interactiveDismissDisabled(working)
    }
}

// Select the property wrapper when the CLI toolchain lacks the SwiftUI macro plugin.
typealias ViewState<Value> = SwiftUI.State<Value>
