import Foundation
import AppKit
import SwiftUI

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

    static func vendor(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// Files left behind by apps that are no longer installed.
    static func orphans() -> [Leftover] {
        var installed = Set<String>()
        let appDirs = ["/Applications", "/Applications/Utilities", "/System/Applications",
                       "/System/Applications/Utilities", FS.home.appendingPathComponent("Applications").path]
        for d in appDirs {
            for u in FS.children(URL(fileURLWithPath: d)) where u.pathExtension == "app" {
                if let b = Bundle(url: u)?.bundleIdentifier?.lowercased() { installed.insert(b) }
            }
        }
        let vendors = Set(installed.map { vendor($0) })
        let running = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier?.lowercased() })

        var out: [Leftover] = []
        let subs = ["Containers", "Saved Application State", "Preferences", "Application Scripts", "HTTPStorages", "WebKit"]
        for sub in subs {
            for c in FS.children(FS.library.appendingPathComponent(sub)) {
                var name = c.lastPathComponent.lowercased()
                for ext in [".plist", ".savedstate", ".binarycookies"] where name.hasSuffix(ext) {
                    name = String(name.dropLast(ext.count))
                }
                let parts = name.split(separator: ".")
                guard parts.count >= 3, !name.contains(" "),
                      !name.hasPrefix("com.apple."), !name.hasPrefix("group.") else { continue }
                if installed.contains(name) || running.contains(name) { continue }
                if installed.contains(where: { name.hasPrefix($0 + ".") }) { continue }
                if vendors.contains(vendor(name)) { continue }
                if NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) != nil { continue }
                let size = FS.size(of: c)
                out.append(Leftover(url: c, size: size, selected: false))
            }
        }
        return out.sorted { $0.size > $1.size }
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

@MainActor
final class OrphanModel: ObservableObject {
    @Published var items: [Leftover] = []
    @Published var scanning = false
    @Published var scannedOnce = false
    @Published var confirmTrash = false
    @Published var message = ""

    var selectedCount: Int { items.filter { $0.selected }.count }
    var selectedTotal: Int64 { items.filter { $0.selected }.reduce(0) { $0 + $1.size } }

    func scan() {
        scanning = true
        message = ""
        Task.detached(priority: .userInitiated) {
            let found = AppScanner.orphans()
            await MainActor.run {
                self.items = found
                self.scanning = false
                self.scannedOnce = true
            }
        }
    }

    func trashSelected() {
        let targets = items.filter { $0.selected }.map { $0.url }
        guard !targets.isEmpty else { return }
        let freed = selectedTotal
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.recycle(targets)
                self.items.removeAll { $0.selected }
                self.message = "Moved \(targets.count) item(s), \(FS.format(freed)), to Trash."
            } catch {
                self.message = "Some items could not be moved: \(error.localizedDescription)"
            }
        }
    }
}

struct OrphansView: View {
    @ObservedObject var model: OrphanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Settings and data left behind by apps you already deleted. Nothing is ticked until you check it.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button(model.scanning ? "Scanning…" : "Scan") { model.scan() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.scanning)
            }

            if model.scanning {
                Spacer()
                HStack { Spacer(); ProgressView("Looking for leftovers…"); Spacer() }
                Spacer()
            } else if model.items.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "folder.badge.minus").font(.system(size: 44)).foregroundStyle(.secondary)
                        Text(model.scannedOnce ? "No leftovers found." : "Find files from apps that are gone.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Spacer()
            } else {
                List {
                    ForEach($model.items) { $l in
                        HStack(spacing: 10) {
                            Toggle("", isOn: $l.selected).labelsHidden()
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.url.lastPathComponent).lineLimit(1)
                                Text(FS.shortPath(l.url.deletingLastPathComponent()))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(FS.format(l.size)).monospacedDigit().foregroundStyle(.secondary)
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([l.url])
                            } label: { Image(systemName: "magnifyingglass") }
                            .buttonStyle(.borderless)
                        }
                    }
                }
                .listStyle(.inset)
            }

            HStack {
                Text(model.message.isEmpty
                     ? "\(model.selectedCount) selected · \(FS.format(model.selectedTotal))"
                     : model.message)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Move to Trash") { model.confirmTrash = true }
                    .disabled(model.selectedCount == 0)
            }
        }
        .padding(20)
        .navigationTitle("App Leftovers")
        .confirmationDialog("Move \(model.selectedCount) item(s) to Trash?", isPresented: $model.confirmTrash) {
            Button("Move to Trash", role: .destructive) { model.trashSelected() }
        } message: {
            Text("You can still get them back from the Trash until you empty it.")
        }
    }
}
