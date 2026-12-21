import Foundation
import AppKit

struct AppInfo: Identifiable {
    let id: String          // full path
    let url: URL
    let name: String
    let fileName: String
    let bundleID: String
    var size: Int64 = 0
}

struct Leftover: Identifiable {
    let id = UUID()
    let url: URL
    let size: Int64
    var selected: Bool = true
}

enum AppScanner {
    static func listApps() -> [AppInfo] {
        let dirs = [URL(fileURLWithPath: "/Applications"), FS.home.appendingPathComponent("Applications")]
        let myID = Bundle.main.bundleIdentifier ?? ""
        var out: [AppInfo] = []
        for d in dirs {
            for u in FS.children(d) where u.pathExtension == "app" {
                let b = Bundle(url: u)
                let bid = b?.bundleIdentifier ?? ""
                if bid.hasPrefix("com.apple.") || (!myID.isEmpty && bid == myID) { continue }
                let file = u.deletingPathExtension().lastPathComponent
                let name = (b?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (b?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? file
                out.append(AppInfo(id: u.path, url: u, name: name, fileName: file, bundleID: bid))
            }
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func leftovers(for app: AppInfo) -> [Leftover] {
        let lib = FS.library
        let subs = ["Application Support", "Caches", "Preferences", "Containers", "Group Containers",
                    "Saved Application State", "Logs", "HTTPStorages", "WebKit", "Cookies",
                    "LaunchAgents", "Application Scripts"]
        let bid = app.bundleID.lowercased()
        let names = Set([app.name, app.fileName].map { $0.lowercased() }.filter { $0.count >= 4 })
        var out: [Leftover] = []
        for s in subs {
            for c in FS.children(lib.appendingPathComponent(s)) {
                let n = c.lastPathComponent.lowercased()
                let base = c.deletingPathExtension().lastPathComponent.lowercased()
                let match = (!bid.isEmpty && n.contains(bid)) || names.contains(n) || names.contains(base)
                if match { out.append(Leftover(url: c, size: FS.size(of: c))) }
            }
        }
        return out.sorted { $0.size > $1.size }
    }
}

@MainActor
final class UninstallerModel: ObservableObject {
    @Published var confirmUninstall = false
    @Published var apps: [AppInfo] = []
    @Published var selectedID: String?
    @Published var leftovers: [Leftover] = []
    @Published var loading = false
    @Published var findingLeftovers = false
    @Published var search = ""
    @Published var message = ""

    var selectedApp: AppInfo? { apps.first { $0.id == selectedID } }

    func load() {
        loading = true
        Task.detached(priority: .userInitiated) {
            let list = AppScanner.listApps()
            await MainActor.run { self.apps = list; self.loading = false }
            // Work out sizes after the list is on screen.
            for app in list {
                let s = FS.size(of: app.url)
                await MainActor.run {
                    if let i = self.apps.firstIndex(where: { $0.id == app.id }) { self.apps[i].size = s }
                }
            }
        }
    }

    func select(_ app: AppInfo) {
        selectedID = app.id
        leftovers = []
        message = ""
        findingLeftovers = true
        Task.detached(priority: .userInitiated) {
            let l = AppScanner.leftovers(for: app)
            await MainActor.run {
                if self.selectedID == app.id { self.leftovers = l; self.findingLeftovers = false }
            }
        }
    }

    func uninstall(_ app: AppInfo) {
        if !app.bundleID.isEmpty {
            for r in NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID) { r.terminate() }
        }
        let targets = [app.url] + leftovers.filter { $0.selected }.map { $0.url }
        let total = app.size + leftovers.filter { $0.selected }.reduce(0) { $0 + $1.size }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            do {
                _ = try await NSWorkspace.shared.recycle(targets)
                self.apps.removeAll { $0.id == app.id }
                self.selectedID = nil
                self.leftovers = []
                self.message = "\(app.name) was removed (\(FS.format(total)) moved to Trash)."
            } catch {
                self.message = "Could not remove \(app.name): \(error.localizedDescription)"
            }
        }
    }
}
