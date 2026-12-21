import Foundation
import AppKit

struct JunkItem: Identifiable {
    let id = UUID()
    let url: URL
    let size: Int64
    var selected: Bool = true
    var note: String? = nil
}

struct JunkCategory: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let useTrash: Bool
    var items: [JunkItem]

    var total: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedTotal: Int64 { items.filter { $0.selected }.reduce(0) { $0 + $1.size } }
    var allSelected: Bool { !items.isEmpty && items.allSatisfy { $0.selected } }
}

enum JunkScanner {
    static func scanAll() -> [JunkCategory] {
        let home = FS.home
        let lib = FS.library
        let myID = Bundle.main.bundleIdentifier ?? "com.nirobislam.macsweep"
        var cats: [JunkCategory] = []

        cats.append(JunkCategory(
            id: "cache", title: "User Cache Files",
            subtitle: "Temporary files that apps rebuild automatically",
            icon: "internaldrive", useTrash: false,
            items: markOpenApps(items(in: [lib.appendingPathComponent("Caches")],
                         skip: [myID, "CloudKit", "com.apple.bird", "FamilyCircle", "com.apple.HomeKit",
                                "ms-playwright", "huggingface", "torch"]))))

        cats.append(JunkCategory(
            id: "logs", title: "Log Files",
            subtitle: "Old app and system logs",
            icon: "doc.text", useTrash: false,
            items: items(in: [lib.appendingPathComponent("Logs")])))

        let dev = lib.appendingPathComponent("Developer")
        var devItems = items(in: [
            dev.appendingPathComponent("Xcode/DerivedData"),
            dev.appendingPathComponent("Xcode/iOS DeviceSupport"),
            dev.appendingPathComponent("CoreSimulator/Caches"),
        ])
        devItems += singles([
            home.appendingPathComponent(".npm/_cacache"),
            home.appendingPathComponent(".gradle/caches"),
        ])
        cats.append(JunkCategory(
            id: "dev", title: "Developer Junk",
            subtitle: "Xcode build data, npm and Gradle caches",
            icon: "hammer", useTrash: false,
            items: devItems.sorted { $0.size > $1.size }))

        let installerExt: Set<String> = ["dmg", "pkg", "mpkg", "iso"]
        let installers = FS.children(home.appendingPathComponent("Downloads"))
            .filter { installerExt.contains($0.pathExtension.lowercased()) }
            .map { JunkItem(url: $0, size: FS.size(of: $0), selected: false) }
            .filter { $0.size > 0 }
            .sorted { $0.size > $1.size }
        cats.append(JunkCategory(
            id: "installers", title: "Old Installers",
            subtitle: ".dmg and .pkg files in Downloads (moved to Trash)",
            icon: "shippingbox", useTrash: true, items: installers))

        let partialExt: Set<String> = ["crdownload", "download", "part", "partial", "opdownload"]
        let partials = FS.children(home.appendingPathComponent("Downloads"))
            .filter { partialExt.contains($0.pathExtension.lowercased()) }
            .map { JunkItem(url: $0, size: FS.size(of: $0)) }
            .sorted { $0.size > $1.size }
        cats.append(JunkCategory(
            id: "partial", title: "Incomplete Downloads",
            subtitle: "Downloads that stopped halfway (moved to Trash)",
            icon: "arrow.down.circle.dotted", useTrash: true, items: partials))

        cats.append(JunkCategory(
            id: "trash", title: "Trash",
            subtitle: "Files already in your Trash",
            icon: "trash", useTrash: false,
            items: items(in: [home.appendingPathComponent(".Trash")])))

        return cats.filter { !$0.items.isEmpty }
    }

    /// Caches of apps that are open right now are left unticked, so they are not pulled out from under the app.
    static func markOpenApps(_ list: [JunkItem]) -> [JunkItem] {
        var keys: [String] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            if let b = app.bundleIdentifier?.lowercased() {
                keys.append(b)
                let parts = b.split(separator: ".")
                if parts.count >= 2 { keys.append(String(parts[1])) }   // e.g. "adobe", "google"
            }
            if let n = app.localizedName?.lowercased() {
                keys.append(n)
                if let first = n.split(separator: " ").first { keys.append(String(first)) }
            }
        }
        let keySet = Set(keys.filter { $0.count >= 4 })
        return list.map { item in
            let name = item.url.lastPathComponent.lowercased()
            let open = keySet.contains(name) || keySet.contains(where: { name.hasPrefix($0 + ".") })
            guard open else { return item }
            var i = item
            i.selected = false
            i.note = "app is open"
            return i
        }
    }

    static func items(in dirs: [URL], skip: [String] = []) -> [JunkItem] {
        var out: [JunkItem] = []
        for d in dirs {
            for c in FS.children(d) {
                let name = c.lastPathComponent
                if name == ".DS_Store" { continue }
                if skip.contains(where: { !$0.isEmpty && name.contains($0) }) { continue }
                let s = FS.size(of: c)
                if s > 0 { out.append(JunkItem(url: c, size: s)) }
            }
        }
        return out.sorted { $0.size > $1.size }
    }

    static func singles(_ urls: [URL]) -> [JunkItem] {
        urls.compactMap { u in
            let s = FS.size(of: u)
            return s > 0 ? JunkItem(url: u, size: s) : nil
        }
    }
}

@MainActor
final class JunkModel: ObservableObject {
    @Published var categories: [JunkCategory] = []
    @Published var scanning = false
    @Published var cleaning = false
    @Published var lastCleaned: Int64? = nil
    @Published var message = ""
    @Published var confirmClean = false

    var selectedTotal: Int64 { categories.reduce(0) { $0 + $1.selectedTotal } }

    func scan() {
        scanning = true
        lastCleaned = nil
        message = ""
        Task.detached(priority: .userInitiated) {
            let result = JunkScanner.scanAll()
            await MainActor.run {
                self.categories = result
                self.scanning = false
                if result.isEmpty { self.lastCleaned = 0 }
            }
        }
    }

    func clean() {
        cleaning = true
        let cats = categories
        Task.detached(priority: .userInitiated) {
            var freed: Int64 = 0
            var failed = 0
            for c in cats {
                for it in c.items where it.selected {
                    do {
                        if c.useTrash {
                            try FileManager.default.trashItem(at: it.url, resultingItemURL: nil)
                        } else {
                            try FileManager.default.removeItem(at: it.url)
                        }
                        freed += it.size
                    } catch {
                        failed += 1
                    }
                }
            }
            let f = freed, fl = failed
            await MainActor.run {
                self.cleaning = false
                self.categories = []
                self.lastCleaned = f
                self.message = fl > 0
                    ? "\(fl) item(s) were in use or protected and were skipped. Giving MacSweep Full Disk Access helps."
                    : ""
            }
        }
    }
}
