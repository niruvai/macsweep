import Foundation
import AppKit
import SwiftUI
import CryptoKit

// MARK: - Duplicates

struct DupFile: Identifiable {
    let id = UUID()
    let url: URL
    let size: Int64
    let modified: Date?
    var selected: Bool
}

struct DupGroup: Identifiable {
    let id = UUID()
    var files: [DupFile]
    var wasted: Int64 { (files.first?.size ?? 0) * Int64(max(files.count - 1, 0)) }
}

enum DuplicateFinder {
    static func find(minBytes: Int64) -> [DupGroup] {
        let libPath = FS.library.path
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let en = FileManager.default.enumerator(
            at: FS.home, includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in true }) else { return [] }

        var bySize: [Int64: [(URL, Date?)]] = [:]
        for case let u as URL in en {
            if u.path.hasPrefix(libPath) { en.skipDescendants(); continue }
            guard let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true,
                  let s = v.fileSize, Int64(s) >= minBytes else { continue }
            bySize[Int64(s), default: []].append((u, v.contentModificationDate))
        }

        var groups: [DupGroup] = []
        for (size, list) in bySize where list.count > 1 {
            // Quick check on the first 64 KB, then a full check only for files that still match.
            var byHead: [String: [(URL, Date?)]] = [:]
            for f in list {
                if let h = hash(f.0, limit: 65_536) { byHead[h, default: []].append(f) }
            }
            for (_, same) in byHead where same.count > 1 {
                var byFull: [String: [(URL, Date?)]] = [:]
                for f in same {
                    if let h = hash(f.0, limit: nil) { byFull[h, default: []].append(f) }
                }
                for (_, dup) in byFull where dup.count > 1 {
                    // Oldest copy is kept (unticked); newer copies are ticked.
                    let sorted = dup.sorted { ($0.1 ?? .distantPast) < ($1.1 ?? .distantPast) }
                    let files = sorted.enumerated().map {
                        DupFile(url: $0.element.0, size: size, modified: $0.element.1, selected: $0.offset > 0)
                    }
                    groups.append(DupGroup(files: files))
                }
            }
        }
        return groups.sorted { $0.wasted > $1.wasted }
    }

    static func hash(_ url: URL, limit: Int?) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        var done = 0
        while true {
            var want = 1 << 20
            if let limit { want = min(want, limit - done) }
            if want <= 0 { break }
            guard let data = try? h.read(upToCount: want), !data.isEmpty else { break }
            hasher.update(data: data)
            done += data.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

@MainActor
final class DuplicatesModel: ObservableObject {
    @Published var groups: [DupGroup] = []
    @Published var scanning = false
    @Published var scannedOnce = false
    @Published var minMB = 1
    @Published var confirmTrash = false
    @Published var message = ""

    var selectedCount: Int { groups.reduce(0) { $0 + $1.files.filter { $0.selected }.count } }
    var selectedTotal: Int64 { groups.reduce(0) { $0 + $1.files.filter { $0.selected }.reduce(0) { $0 + $1.size } } }

    func scan() {
        scanning = true
        message = ""
        let minBytes = Int64(minMB) * 1024 * 1024
        Task.detached(priority: .userInitiated) {
            let found = DuplicateFinder.find(minBytes: minBytes)
            await MainActor.run {
                self.groups = found
                self.scanning = false
                self.scannedOnce = true
            }
        }
    }

    func trashSelected() {
        let targets = groups.flatMap { $0.files.filter { $0.selected }.map { $0.url } }
        guard !targets.isEmpty else { return }
        let freed = selectedTotal
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.recycle(targets)
                for i in self.groups.indices { self.groups[i].files.removeAll { $0.selected } }
                self.groups.removeAll { $0.files.count < 2 }
                self.message = "Moved \(targets.count) copies, \(FS.format(freed)), to Trash."
            } catch {
                self.message = "Some files could not be moved: \(error.localizedDescription)"
            }
        }
    }
}

struct DuplicatesView: View {
    @ObservedObject var model: DuplicatesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Picker("Bigger than", selection: $model.minMB) {
                    Text("1 MB").tag(1)
                    Text("10 MB").tag(10)
                    Text("100 MB").tag(100)
                }
                .frame(width: 200)
                Text("The oldest copy in each group is kept.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(model.scanning ? "Scanning…" : "Scan") { model.scan() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.scanning)
            }

            if model.scanning {
                Spacer()
                HStack { Spacer(); ProgressView("Comparing files…"); Spacer() }
                Spacer()
            } else if model.groups.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "square.on.square").font(.system(size: 44)).foregroundStyle(.secondary)
                        Text(model.scannedOnce ? "No duplicate files found." : "Find identical copies of the same file.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Spacer()
            } else {
                List {
                    ForEach($model.groups) { $g in
                        Section {
                            ForEach($g.files) { $f in
                                HStack(spacing: 10) {
                                    Toggle("", isOn: $f.selected).labelsHidden()
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path))
                                        .resizable().frame(width: 22, height: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.url.lastPathComponent).lineLimit(1)
                                        Text(FS.shortPath(f.url.deletingLastPathComponent()))
                                            .font(.caption).foregroundStyle(.secondary)
                                            .lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    if let d = f.modified {
                                        Text(d, style: .date).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Button {
                                        NSWorkspace.shared.activateFileViewerSelecting([f.url])
                                    } label: { Image(systemName: "magnifyingglass") }
                                    .buttonStyle(.borderless)
                                }
                            }
                        } header: {
                            Text("\(g.files.count) copies · \(FS.format(g.files.first?.size ?? 0)) each")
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
        .navigationTitle("Duplicates")
        .confirmationDialog("Move \(model.selectedCount) duplicate(s) to Trash?", isPresented: $model.confirmTrash) {
            Button("Move to Trash", role: .destructive) { model.trashSelected() }
        } message: {
            Text("You can still get them back from the Trash until you empty it.")
        }
    }
}

// MARK: - Space Lens

struct SpaceEntry: Identifiable {
    let id: String
    let url: URL
    let size: Int64
    let isDir: Bool
}

@MainActor
final class SpaceLensModel: ObservableObject {
    @Published var path: URL = FS.home
    @Published var entries: [SpaceEntry] = []
    @Published var loading = false
    @Published var pending: SpaceEntry? = nil
    @Published var message = ""
    private var token = UUID()

    var total: Int64 { entries.reduce(0) { $0 + $1.size } }

    /// Folders that must never be thrown away from here.
    func isProtected(_ url: URL) -> Bool {
        let home = FS.home.path
        let keep: Set<String> = [
            "/", "/Applications", "/Library", "/System", "/Users", "/private", "/usr", "/bin", "/sbin", "/opt", "/etc", "/var",
            home, home + "/Library", home + "/Desktop", home + "/Documents", home + "/Downloads",
            home + "/Pictures", home + "/Movies", home + "/Music", home + "/Public", home + "/Applications",
        ]
        let p = url.standardizedFileURL.path
        if keep.contains(p) { return true }
        // Anything directly inside ~/Library or /Library holds settings other apps rely on.
        let parent = url.deletingLastPathComponent().standardizedFileURL.path
        return parent == "/" || parent == "/System" || parent == home + "/Library" || parent == "/Library"
    }

    func open(_ url: URL) {
        path = url
        load()
    }

    func up() {
        guard path.path != "/" else { return }
        open(path.deletingLastPathComponent())
    }

    func load() {
        loading = true
        entries = []
        message = ""
        let t = UUID()
        token = t
        let dir = path
        Task.detached(priority: .userInitiated) {
            var list: [SpaceEntry] = []
            // At the top of the disk, skip links that would count the same files twice.
            let skip: Set<String> = dir.path == "/" ? ["System", "Volumes", "dev"] : []
            for c in FS.children(dir) where !skip.contains(c.lastPathComponent) {
                var isDir: ObjCBool = false
                _ = FileManager.default.fileExists(atPath: c.path, isDirectory: &isDir)
                let pkg = (try? c.resourceValues(forKeys: [.isPackageKey]))?.isPackage ?? false
                list.append(SpaceEntry(id: c.path, url: c, size: FS.size(of: c), isDir: isDir.boolValue && !pkg))
            }
            let sorted = list.sorted { $0.size > $1.size }
            await MainActor.run {
                if self.token == t {
                    self.entries = sorted
                    self.loading = false
                }
            }
        }
    }

    func trash(_ e: SpaceEntry) {
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.recycle([e.url])
                self.entries.removeAll { $0.id == e.id }
                self.message = "Moved \(e.url.lastPathComponent) (\(FS.format(e.size))) to Trash."
            } catch {
                self.message = "Could not move it: \(error.localizedDescription)"
            }
        }
    }
}

struct SpaceLensView: View {
    @ObservedObject var model: SpaceLensModel

    private var maxSize: Int64 { max(model.entries.first?.size ?? 1, 1) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { model.up() } label: { Image(systemName: "chevron.left") }
                    .disabled(model.path.path == "/" || model.loading)
                Text(FS.shortPath(model.path)).font(.headline).lineLimit(1).truncationMode(.head)
                Spacer()
                Menu("Go to") {
                    Button("Home folder") { model.open(FS.home) }
                    Button("Applications") { model.open(URL(fileURLWithPath: "/Applications")) }
                    Button("Library") { model.open(FS.library) }
                    Button("Whole disk") { model.open(URL(fileURLWithPath: "/")) }
                }
                .frame(width: 110)
                Button("Refresh") { model.load() }.disabled(model.loading)
            }

            if model.loading {
                Spacer()
                HStack { Spacer(); ProgressView("Measuring folders…"); Spacer() }
                Spacer()
            } else {
                List(model.entries) { e in
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: e.url.path))
                            .resizable().frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(e.url.lastPathComponent).lineLimit(1)
                            GeometryReader { g in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(LinearGradient(colors: [.teal, .blue], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: max(2, g.size.width * CGFloat(Double(e.size) / Double(maxSize))))
                            }
                            .frame(height: 6)
                        }
                        Text(FS.format(e.size)).monospacedDigit().frame(width: 80, alignment: .trailing)
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([e.url])
                        } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless)
                        .help("Show in Finder")
                        if model.isProtected(e.url) {
                            Image(systemName: "lock.fill").foregroundStyle(.secondary)
                                .help("Important system folder, can't be removed here")
                        } else {
                            Button { model.pending = e } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                                .help("Move to Trash")
                        }
                        if e.isDir {
                            Button { model.open(e.url) } label: { Image(systemName: "chevron.right") }
                                .buttonStyle(.borderless)
                                .help("Open folder")
                        } else {
                            Image(systemName: "chevron.right").opacity(0)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }

            Text(model.message.isEmpty ? "This folder: \(FS.format(model.total))" : model.message)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .navigationTitle("Space Lens")
        .onAppear { if model.entries.isEmpty && !model.loading { model.load() } }
        .confirmationDialog("Move \(model.pending?.url.lastPathComponent ?? "this") to Trash?",
                            isPresented: Binding(get: { model.pending != nil },
                                                 set: { if !$0 { model.pending = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let e = model.pending { model.trash(e) }
            }
        } message: {
            Text("You can still get it back from the Trash until you empty it.")
        }
    }
}
