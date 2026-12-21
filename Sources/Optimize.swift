import Foundation
import AppKit
import SwiftUI
import Darwin

struct MaintenanceTask: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let command: String
    let admin: Bool
}

struct AgentItem: Identifiable {
    let id: String
    let url: URL
    let label: String
    let program: String
    let scope: String
    let isUser: Bool
}

struct AppMemory: Identifiable {
    let id: pid_t
    let name: String
    let bytes: UInt64
    let app: NSRunningApplication
}

enum Optimizer {
    static let tasks: [MaintenanceTask] = [
        MaintenanceTask(id: "ram", title: "Free Up RAM",
                        detail: "Clears inactive memory so apps have more room.",
                        icon: "memorychip", command: "/usr/sbin/purge", admin: true),
        MaintenanceTask(id: "dns", title: "Flush DNS Cache",
                        detail: "Fixes websites that won't load or open the wrong page.",
                        icon: "network", command: "dscacheutil -flushcache; killall -HUP mDNSResponder", admin: true),
        MaintenanceTask(id: "spotlight", title: "Reindex Spotlight",
                        detail: "Fixes slow or wrong Spotlight search results.",
                        icon: "magnifyingglass", command: "mdutil -E /", admin: true),
        MaintenanceTask(id: "launch", title: "Rebuild Launch Services",
                        detail: "Removes duplicate apps from the 'Open With' menu.",
                        icon: "arrow.triangle.2.circlepath",
                        command: "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -r -domain local -domain system -domain user",
                        admin: false),
        MaintenanceTask(id: "snapshots", title: "Thin Time Machine Snapshots",
                        detail: "Frees space held by local Time Machine snapshots.",
                        icon: "clock.arrow.circlepath",
                        command: "tmutil thinlocalsnapshots / 999999999999 4", admin: true),
        MaintenanceTask(id: "periodic", title: "Run Maintenance Scripts",
                        detail: "Runs macOS's built-in daily, weekly and monthly clean-up.",
                        icon: "wrench.and.screwdriver",
                        command: "if [ -x /usr/sbin/periodic ]; then /usr/sbin/periodic daily weekly monthly; fi",
                        admin: true),
    ]

    static func agents() -> [AgentItem] {
        let sources: [(URL, String, Bool)] = [
            (FS.library.appendingPathComponent("LaunchAgents"), "Your account", true),
            (URL(fileURLWithPath: "/Library/LaunchAgents"), "All users", false),
            (URL(fileURLWithPath: "/Library/LaunchDaemons"), "System", false),
        ]
        var out: [AgentItem] = []
        for (dir, scope, isUser) in sources {
            for f in FS.children(dir) where f.pathExtension == "plist" {
                let dict = (NSDictionary(contentsOf: f) as? [String: Any]) ?? [:]
                let label = (dict["Label"] as? String) ?? f.deletingPathExtension().lastPathComponent
                var program = (dict["Program"] as? String) ?? ""
                if program.isEmpty, let args = dict["ProgramArguments"] as? [String], let first = args.first {
                    program = first
                }
                out.append(AgentItem(id: f.path, url: f, label: label, program: program, scope: scope, isUser: isUser))
            }
        }
        return out.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
    }

    static func footprint(of pid: pid_t) -> UInt64 {
        var info = rusage_info_v4()
        let r = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return r == 0 ? info.ri_phys_footprint : 0
    }

    static func appMemory() -> [AppMemory] {
        let mine = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != mine }
            .map { AppMemory(id: $0.processIdentifier, name: $0.localizedName ?? "App",
                             bytes: footprint(of: $0.processIdentifier), app: $0) }
            .sorted { $0.bytes > $1.bytes }
    }
}

@MainActor
final class OptimizeModel: ObservableObject {
    @Published var status: [String: String] = [:]
    @Published var running: Set<String> = []
    @Published var agents: [AgentItem] = []
    @Published var apps: [AppMemory] = []
    @Published var pendingAgent: AgentItem? = nil
    @Published var message = ""

    func refresh() {
        Task.detached(priority: .userInitiated) {
            let a = Optimizer.agents()
            let m = Optimizer.appMemory()
            await MainActor.run {
                self.agents = a
                self.apps = Array(m.prefix(10))
            }
        }
    }

    func run(_ t: MaintenanceTask) {
        running.insert(t.id)
        status[t.id] = "Running…"
        Task.detached(priority: .userInitiated) {
            let result = Shell.run(t.command, admin: t.admin)
            await MainActor.run {
                self.running.remove(t.id)
                if result.ok {
                    self.status[t.id] = "Done ✓"
                } else if result.output.contains("-128") || result.output.lowercased().contains("cancel") {
                    self.status[t.id] = "Cancelled"
                } else {
                    self.status[t.id] = "Failed"
                }
            }
        }
    }

    func quit(_ a: AppMemory) {
        a.app.terminate()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            self.refresh()
        }
    }

    func remove(_ a: AgentItem) {
        if a.isUser {
            _ = Shell.run("launchctl bootout gui/\(getuid()) '\(a.url.path)'", admin: false)
        }
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.recycle([a.url])
                self.agents.removeAll { $0.id == a.id }
                self.message = "\(a.label) was moved to Trash. It stops fully after your next restart."
            } catch {
                self.message = "Could not remove \(a.label): \(error.localizedDescription)"
            }
        }
    }
}

struct OptimizeView: View {
    @ObservedObject var model: OptimizeModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                card("Maintenance") {
                    ForEach(Optimizer.tasks) { t in
                        HStack(spacing: 12) {
                            Image(systemName: t.icon).frame(width: 26).foregroundStyle(Color.blue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).font(.headline)
                                Text(t.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let s = model.status[t.id] {
                                Text(s).font(.caption).foregroundStyle(.secondary)
                            }
                            Button("Run") { model.run(t) }
                                .disabled(model.running.contains(t.id))
                        }
                        .padding(.vertical, 4)
                    }
                    Text("Some tasks ask for your Mac password first.")
                        .font(.caption2).foregroundStyle(.secondary)
                }

                card("Apps using the most memory") {
                    if model.apps.isEmpty {
                        Text("Loading…").foregroundStyle(.secondary)
                    }
                    ForEach(model.apps) { a in
                        HStack(spacing: 10) {
                            if let icon = a.app.icon {
                                Image(nsImage: icon).resizable().frame(width: 22, height: 22)
                            }
                            Text(a.name).lineLimit(1)
                            Spacer()
                            Text(FS.formatMemory(a.bytes)).monospacedDigit().foregroundStyle(.secondary)
                            Button("Quit") { model.quit(a) }.controlSize(.small)
                        }
                    }
                    Button("Refresh") { model.refresh() }.controlSize(.small)
                }

                card("Launch Agents & Background Items") {
                    HStack {
                        Text("Programs that start on their own when you log in or in the background.")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Login Items Settings") {
                            if let u = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
                                NSWorkspace.shared.open(u)
                            }
                        }
                        .controlSize(.small)
                    }
                    if model.agents.isEmpty {
                        Text("None found.").foregroundStyle(.secondary)
                    }
                    ForEach(model.agents) { a in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.label).lineLimit(1)
                                Text("\(a.scope) · \(a.program)").font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([a.url])
                            } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.borderless)
                            Button("Remove") { model.pendingAgent = a }.controlSize(.small)
                        }
                    }
                }

                if !model.message.isEmpty {
                    Text(model.message).foregroundStyle(.secondary)
                }
            }
            .padding(20)
        }
        .navigationTitle("Optimization")
        .onAppear { model.refresh() }
        .confirmationDialog("Remove \(model.pendingAgent?.label ?? "this item")?",
                            isPresented: Binding(get: { model.pendingAgent != nil },
                                                 set: { if !$0 { model.pendingAgent = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let a = model.pendingAgent { model.remove(a) }
            }
        } message: {
            Text("The app it belongs to may stop working fully. You can put it back from the Trash.")
        }
    }

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08)))
        }
    }
}
