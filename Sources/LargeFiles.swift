import Foundation
import AppKit

struct BigFile: Identifiable {
    let id = UUID()
    let url: URL
    let size: Int64
    let lastOpened: Date?
    var selected: Bool = false

    var isOld: Bool {
        guard let d = lastOpened else { return false }
        return d < Date().addingTimeInterval(-180 * 86400)
    }
}

enum LargeFileScanner {
    static func find(minBytes: Int64) -> [BigFile] {
        let home = FS.home
        let libPath = FS.library.path
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey,
                                      .contentAccessDateKey, .contentModificationDateKey]
        guard let en = FileManager.default.enumerator(
            at: home, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }) else { return [] }

        var out: [BigFile] = []
        for case let u as URL in en {
            if u.path.hasPrefix(libPath) { en.skipDescendants(); continue }
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let s = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            if s >= minBytes {
                out.append(BigFile(url: u, size: s, lastOpened: v.contentAccessDate ?? v.contentModificationDate))
            }
        }
        return Array(out.sorted { $0.size > $1.size }.prefix(1000))
    }
}

@MainActor
final class LargeFilesModel: ObservableObject {
    @Published var confirmTrash = false
    @Published var files: [BigFile] = []
    @Published var scanning = false
    @Published var minMB = 100
    @Published var onlyOld = false
    @Published var message = ""
    @Published var scannedOnce = false

    var selectedTotal: Int64 { files.filter { $0.selected }.reduce(0) { $0 + $1.size } }
    var selectedCount: Int { files.filter { $0.selected }.count }

    func scan() {
        scanning = true
        message = ""
        let minBytes = Int64(minMB) * 1024 * 1024
        Task.detached(priority: .userInitiated) {
            let found = LargeFileScanner.find(minBytes: minBytes)
            await MainActor.run {
                self.files = found
                self.scanning = false
                self.scannedOnce = true
            }
        }
    }

    func trashSelected() {
        let targets = files.filter { $0.selected }.map { $0.url }
        guard !targets.isEmpty else { return }
        let freed = selectedTotal
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.recycle(targets)
                self.files.removeAll { $0.selected }
                self.message = "Moved \(targets.count) file(s), \(FS.format(freed)), to Trash."
            } catch {
                self.message = "Some files could not be moved: \(error.localizedDescription)"
            }
        }
    }
}
