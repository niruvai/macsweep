import AppKit
import Foundation

/// Checks GitHub Releases for a newer MacSweep and installs it in place.
@MainActor
final class Updater: ObservableObject {
    static let repo = "niruvai/macsweep"

    @Published var latestVersion: String? = nil
    @Published var updateAvailable = false
    @Published var working = false
    @Published var status = ""
    @Published var autoInstall: Bool = (UserDefaults.standard.object(forKey: "autoInstallUpdates") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoInstall, forKey: "autoInstallUpdates") }
    }

    private var downloadURL: URL? = nil
    private var started = false
    private var timer: Timer?

    var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0"
    }

    func start() {
        guard !started else { return }
        started = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            self.check(manual: false)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(manual: false) }
        }
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    func check(manual: Bool) {
        if working { return }
        if manual { status = "Checking…" }
        guard let url = URL(string: "https://api.github.com/repos/\(Updater.repo)/releases/latest") else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.cachePolicy = .reloadIgnoringLocalCacheData
        Task { @MainActor in
            guard let res = try? await URLSession.shared.data(for: req),
                  let json = try? JSONSerialization.jsonObject(with: res.0) as? [String: Any],
                  let tag = json["tag_name"] as? String else {
                if manual { self.status = "Couldn't check right now" }
                return
            }
            let v = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let assets = (json["assets"] as? [[String: Any]]) ?? []
            let zip = assets.first { (($0["name"] as? String) ?? "").hasSuffix(".zip") }
            self.latestVersion = v
            self.downloadURL = (zip?["browser_download_url"] as? String).flatMap { URL(string: $0) }
            self.updateAvailable = self.downloadURL != nil && Updater.isNewer(v, than: self.currentVersion)
            if self.updateAvailable {
                self.status = "Version \(v) is available"
                if !manual && self.autoInstall { self.install() }
            } else {
                self.status = manual ? "You're up to date" : ""
            }
        }
    }

    func install() {
        guard let url = downloadURL, !working else { return }
        working = true
        status = "Downloading update…"
        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let work = fm.temporaryDirectory.appendingPathComponent("MacSweepUpdate-\(UUID().uuidString)")
            guard let res = try? await URLSession.shared.download(from: url),
                  (try? fm.createDirectory(at: work, withIntermediateDirectories: true)) != nil else {
                await MainActor.run { self.working = false; self.status = "Download failed" }
                return
            }
            let zipURL = work.appendingPathComponent("update.zip")
            try? fm.moveItem(at: res.0, to: zipURL)
            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            unzip.arguments = ["-x", "-k", zipURL.path, work.path]
            try? unzip.run()
            unzip.waitUntilExit()
            let items = (try? fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)) ?? []
            guard let newApp = items.first(where: { $0.pathExtension == "app" }) else {
                await MainActor.run { self.working = false; self.status = "Update package is invalid" }
                return
            }
            let target = Bundle.main.bundleURL.path
            let pid = ProcessInfo.processInfo.processIdentifier
            let script = """
            while kill -0 \(pid) 2>/dev/null; do sleep 0.3; done
            rm -rf "\(target)"
            /usr/bin/ditto "\(newApp.path)" "\(target)"
            /usr/bin/xattr -dr com.apple.quarantine "\(target)" 2>/dev/null
            /usr/bin/open "\(target)"
            rm -rf "\(work.path)"
            """
            let sh = Process()
            sh.executableURL = URL(fileURLWithPath: "/bin/bash")
            sh.arguments = ["-c", script]
            do {
                try sh.run()
                await MainActor.run {
                    self.status = "Installing…"
                    NSApp.terminate(nil)
                }
            } catch {
                await MainActor.run { self.working = false; self.status = "Update failed" }
            }
        }
    }
}
