import SwiftUI
import AppKit

@main
struct MacSweepApp: App {
    @StateObject private var nav = NavModel()

    var body: some Scene {
        WindowGroup("MacSweep") {
            ContentView(nav: nav)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("Go") {
                ForEach(Array(Pane.allCases.enumerated()), id: \.element) { item in
                    Button(item.element.rawValue) { nav.pane = item.element }
                        .keyboardShortcut(KeyEquivalent(Character(String(item.offset + 1))))
                }
            }
        }

        MenuBarExtra("MacSweep", systemImage: "sparkles") {
            MenuBarView()
        }
        .menuBarExtraStyle(.window)
    }
}

enum Pane: String, CaseIterable, Identifiable {
    case smart = "Smart Scan"
    case lens = "Space Lens"
    case large = "Large & Old Files"
    case duplicates = "Duplicates"
    case uninstaller = "Uninstaller"
    case leftovers = "App Leftovers"
    case optimize = "Optimization"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .smart: return "sparkles"
        case .lens: return "circle.hexagongrid"
        case .large: return "doc.on.doc"
        case .duplicates: return "square.on.square"
        case .uninstaller: return "xmark.app"
        case .leftovers: return "folder.badge.minus"
        case .optimize: return "speedometer"
        }
    }
    var section: String {
        switch self {
        case .smart: return "Cleanup"
        case .lens, .large, .duplicates: return "My Clutter"
        case .uninstaller, .leftovers: return "Applications"
        case .optimize: return "Performance"
        }
    }
}

@MainActor
final class NavModel: ObservableObject {
    @Published var pane: Pane? = .smart
}

struct ContentView: View {
    @ObservedObject var nav: NavModel
    @StateObject private var junk = JunkModel()
    @StateObject private var lens = SpaceLensModel()
    @StateObject private var large = LargeFilesModel()
    @StateObject private var dups = DuplicatesModel()
    @StateObject private var apps = UninstallerModel()
    @StateObject private var orphans = OrphanModel()
    @StateObject private var optimize = OptimizeModel()

    private let sections = ["Cleanup", "My Clutter", "Applications", "Performance"]

    var body: some View {
        NavigationSplitView {
            List {
                ForEach(sections, id: \.self) { sec in
                    Section(sec) {
                        ForEach(Pane.allCases.filter { $0.section == sec }) { p in
                            SidebarButton(pane: p, selected: (nav.pane ?? .smart) == p) {
                                nav.pane = p
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 200, ideal: 220)
            .safeAreaInset(edge: .bottom) {
                Button {
                    FS.openFullDiskAccessSettings()
                } label: {
                    Label("Full Disk Access", systemImage: "lock.open")
                }
                .buttonStyle(.borderless)
                .padding(10)
                .help("Give MacSweep Full Disk Access so it can clean everything")
            }
        } detail: {
            switch nav.pane ?? .smart {
            case .smart: SmartScanView(model: junk)
            case .lens: SpaceLensView(model: lens)
            case .large: LargeFilesView(model: large)
            case .duplicates: DuplicatesView(model: dups)
            case .uninstaller: UninstallerView(model: apps)
            case .leftovers: OrphansView(model: orphans)
            case .optimize: OptimizeView(model: optimize)
            }
        }
        .frame(minWidth: 960, minHeight: 640)
    }
}

// MARK: - Shared pieces

struct SidebarButton: View {
    let pane: Pane
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(pane.rawValue, systemImage: pane.icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 5)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
                .foregroundStyle(selected ? Color.white : Color.primary)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(selected ? Color.accentColor : Color.clear)
                )
        }
        .buttonStyle(.plain)
        .listRowInsets(EdgeInsets(top: 1, leading: 6, bottom: 1, trailing: 6))
    }
}

struct StatCard: View {
    let title: String
    let icon: String
    let value: String
    let fraction: Double
    let tint: Color
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: icon).font(.headline)
                Spacer()
                if let actionTitle, let action {
                    Button(actionTitle, action: action).controlSize(.small)
                }
            }
            ProgressView(value: min(max(fraction, 0), 1)).tint(tint)
            Text(value).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.primary.opacity(0.08)))
    }
}

@MainActor
final class StatsModel: ObservableObject {
    @Published var diskTotal: Int64 = 0
    @Published var diskFree: Int64 = 0
    @Published var ramUsed: UInt64 = 0
    @Published var ramTotal: UInt64 = 0
    @Published var swapUsed: UInt64 = 0
    @Published var cpu: Double = 0
    @Published var freeingRAM = false
    private var timer: Timer?
    private var lastTicks: (busy: UInt64, total: UInt64) = (0, 0)

    var diskUsed: Int64 { max(diskTotal - diskFree, 0) }
    var diskFraction: Double { diskTotal > 0 ? Double(diskUsed) / Double(diskTotal) : 0 }
    var ramFraction: Double { ramTotal > 0 ? Double(ramUsed) / Double(ramTotal) : 0 }
    var memoryText: String {
        var t = "\(FS.formatMemory(ramUsed)) of \(FS.formatMemory(ramTotal)) used"
        if swapUsed > 0 { t += " · swap \(FS.formatMemory(swapUsed))" }
        return t
    }

    init() {
        lastTicks = SystemInfo.cpuTicks()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        let d = SystemInfo.disk()
        diskTotal = d.total
        diskFree = d.free
        let m = SystemInfo.memory()
        ramUsed = m.used
        ramTotal = m.total
        swapUsed = SystemInfo.swapUsed()
        let t = SystemInfo.cpuTicks()
        let dt = t.total &- lastTicks.total
        if dt > 0 && t.total > lastTicks.total { cpu = Double(t.busy &- lastTicks.busy) / Double(dt) }
        lastTicks = t
    }

    func freeRAM() {
        freeingRAM = true
        Task.detached(priority: .userInitiated) {
            _ = Shell.run("/usr/sbin/purge", admin: true)
            await MainActor.run {
                self.freeingRAM = false
                self.refresh()
            }
        }
    }
}

struct MenuBarView: View {
    @StateObject private var stats = StatsModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("MacSweep", systemImage: "sparkles").font(.headline)
            meter("CPU", "\(Int((stats.cpu * 100).rounded()))%", stats.cpu, .orange)
            meter("Memory", "\(FS.formatMemory(stats.ramUsed)) of \(FS.formatMemory(stats.ramTotal))", stats.ramFraction, .purple)
            meter("Storage", "\(FS.format(stats.diskFree)) free", stats.diskFraction, .blue)
            HStack {
                Button(stats.freeingRAM ? "Freeing…" : "Free Up RAM") { stats.freeRAM() }
                    .disabled(stats.freeingRAM)
                Spacer()
                Button("Open MacSweep") {
                    NSApp.activate(ignoringOtherApps: true)
                    for w in NSApp.windows where w.canBecomeMain { w.makeKeyAndOrderFront(nil) }
                }
            }
            Divider()
            Button("Quit MacSweep") { NSApp.terminate(nil) }
                .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 290)
    }

    private func meter(_ title: String, _ value: String, _ fraction: Double, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text(value).font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            ProgressView(value: min(max(fraction, 0), 1)).tint(tint)
        }
    }
}

// MARK: - Smart Scan

struct SmartScanView: View {
    @ObservedObject var model: JunkModel
    @StateObject private var stats = StatsModel()

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 14) {
                StatCard(title: "Storage", icon: "internaldrive.fill",
                         value: "\(FS.format(stats.diskUsed)) used · \(FS.format(stats.diskFree)) free of \(FS.format(stats.diskTotal))",
                         fraction: stats.diskFraction, tint: .blue)
                StatCard(title: "Memory", icon: "memorychip",
                         value: stats.memoryText,
                         fraction: stats.ramFraction, tint: .purple,
                         actionTitle: stats.freeingRAM ? "Freeing…" : "Free Up RAM",
                         action: { stats.freeRAM() })
                StatCard(title: "CPU", icon: "cpu",
                         value: "\(Int((stats.cpu * 100).rounded()))% in use",
                         fraction: stats.cpu, tint: .orange)
            }

            VStack(spacing: 10) {
                if model.scanning || model.cleaning {
                    ProgressView().controlSize(.large)
                    Text(model.scanning ? "Scanning your Mac…" : "Cleaning…").foregroundStyle(.secondary)
                } else if model.categories.isEmpty {
                    Image(systemName: "sparkles")
                        .font(.system(size: 56))
                        .foregroundStyle(LinearGradient(colors: [.teal, .blue], startPoint: .top, endPoint: .bottom))
                    if let freed = model.lastCleaned {
                        Text(freed > 0 ? "Freed \(FS.format(freed)). Your Mac is clean!" : "Nothing to clean. Your Mac is clean!")
                            .font(.title3.weight(.semibold))
                    } else {
                        Text("Find junk files and free up space").font(.title3.weight(.semibold))
                    }
                } else {
                    Text(FS.format(model.selectedTotal))
                        .font(.system(size: 46, weight: .bold, design: .rounded))
                        .foregroundStyle(LinearGradient(colors: [.teal, .blue], startPoint: .leading, endPoint: .trailing))
                    Text("of junk selected").foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    if model.categories.isEmpty {
                        Button { model.scan() } label: {
                            Text("Scan").frame(width: 120)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button("Rescan") { model.scan() }
                        Button { model.clean() } label: {
                            Text("Clean").frame(width: 120)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.selectedTotal == 0)
                    }
                }
                .controlSize(.large)
                .disabled(model.scanning || model.cleaning)
            }
            .padding(.vertical, 6)

            if !model.categories.isEmpty && !model.scanning && !model.cleaning {
                List {
                    ForEach($model.categories) { $c in
                        CategoryRow(category: $c)
                    }
                }
                .listStyle(.inset)
            } else {
                Spacer()
            }

            if !model.message.isEmpty {
                HStack {
                    Text(model.message).font(.caption).foregroundStyle(.secondary)
                    Button("Open Settings") { FS.openFullDiskAccessSettings() }.controlSize(.small)
                }
            }
        }
        .padding(20)
        .navigationTitle("Smart Scan")
    }
}

struct CategoryRow: View {
    @Binding var category: JunkCategory

    var body: some View {
        DisclosureGroup {
            ForEach($category.items) { $item in
                HStack {
                    Toggle("", isOn: $item.selected).labelsHidden()
                    Text(item.url.lastPathComponent).lineLimit(1)
                    if let note = item.note {
                        Text(note).font(.caption).foregroundStyle(Color.orange)
                    }
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([item.url])
                    } label: { Image(systemName: "magnifyingglass") }
                    .buttonStyle(.borderless)
                    Text(FS.format(item.size)).foregroundStyle(.secondary).monospacedDigit()
                        .frame(width: 80, alignment: .trailing)
                }
            }
        } label: {
            HStack(spacing: 10) {
                Toggle("", isOn: Binding(
                    get: { category.allSelected },
                    set: { v in for i in category.items.indices { category.items[i].selected = v } }
                )).labelsHidden()
                Image(systemName: category.icon).frame(width: 22).foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text(category.title).font(.headline)
                    Text(category.subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(FS.format(category.selectedTotal)) / \(FS.format(category.total))")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.vertical, 4)
        }
    }
}

// MARK: - Large & Old Files

struct LargeFilesView: View {
    @ObservedObject var model: LargeFilesModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Picker("Bigger than", selection: $model.minMB) {
                    Text("50 MB").tag(50)
                    Text("100 MB").tag(100)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
                .frame(width: 200)
                Toggle("Only files not opened in 6+ months", isOn: $model.onlyOld)
                Spacer()
                Button(model.scanning ? "Scanning…" : "Scan") { model.scan() }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.scanning)
            }

            if model.scanning {
                Spacer()
                HStack { Spacer(); ProgressView("Looking through your files…"); Spacer() }
                Spacer()
            } else if model.files.isEmpty {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 8) {
                        Image(systemName: "doc.on.doc").font(.system(size: 44)).foregroundStyle(.secondary)
                        Text(model.scannedOnce ? "No large files found." : "Find big files you forgot about.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Spacer()
            } else {
                List {
                    ForEach($model.files) { $f in
                        if !model.onlyOld || f.isOld {
                            HStack(spacing: 10) {
                                Toggle("", isOn: $f.selected).labelsHidden()
                                Image(nsImage: NSWorkspace.shared.icon(forFile: f.url.path))
                                    .resizable().frame(width: 26, height: 26)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.url.lastPathComponent).lineLimit(1)
                                    Text(FS.shortPath(f.url.deletingLastPathComponent()))
                                        .font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle)
                                }
                                Spacer()
                                if let d = f.lastOpened {
                                    Text(d, style: .date).font(.caption)
                                        .foregroundStyle(f.isOld ? Color.orange : Color.secondary)
                                }
                                Text(FS.format(f.size)).monospacedDigit()
                                    .frame(width: 80, alignment: .trailing)
                                Button {
                                    NSWorkspace.shared.activateFileViewerSelecting([f.url])
                                } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless)
                                .help("Show in Finder")
                            }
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
        .navigationTitle("Large & Old Files")
        .confirmationDialog("Move \(model.selectedCount) file(s) to Trash?", isPresented: $model.confirmTrash) {
            Button("Move to Trash", role: .destructive) { model.trashSelected() }
        } message: {
            Text("You can still get them back from the Trash until you empty it.")
        }
    }
}

// MARK: - Uninstaller

struct UninstallerView: View {
    @ObservedObject var model: UninstallerModel

    private var filtered: [AppInfo] {
        model.search.isEmpty ? model.apps
            : model.apps.filter { $0.name.localizedCaseInsensitiveContains(model.search) }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                TextField("Search apps", text: $model.search)
                    .textFieldStyle(.roundedBorder)
                    .padding(10)
                if model.loading {
                    Spacer(); ProgressView(); Spacer()
                } else {
                    List(filtered, selection: Binding<String?>(
                        get: { model.selectedID },
                        set: { id in
                            if let id, let a = model.apps.first(where: { $0.id == id }) { model.select(a) }
                        })) { app in
                        HStack(spacing: 10) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                .resizable().frame(width: 28, height: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.name).lineLimit(1)
                                Text(app.size > 0 ? FS.format(app.size) : "…")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .frame(width: 300)

            Divider()

            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle("Uninstaller")
        .onAppear { if model.apps.isEmpty { model.load() } }
    }

    @ViewBuilder private var detail: some View {
        if let app = model.selectedApp {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                        .resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(app.name).font(.title2.weight(.semibold))
                        Text(app.bundleID.isEmpty ? app.url.path : app.bundleID)
                            .font(.caption).foregroundStyle(.secondary)
                        Text("App: \(FS.format(app.size))").font(.callout)
                    }
                }
                Text("Leftover files").font(.headline)
                if model.findingLeftovers {
                    ProgressView().controlSize(.small)
                } else if model.leftovers.isEmpty {
                    Text("No leftover files found.").foregroundStyle(.secondary)
                } else {
                    List {
                        ForEach($model.leftovers) { $l in
                            HStack {
                                Toggle("", isOn: $l.selected).labelsHidden()
                                Text(FS.shortPath(l.url)).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(FS.format(l.size)).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    .listStyle(.inset)
                }
                Spacer(minLength: 0)
                HStack {
                    let extra = model.leftovers.filter { $0.selected }.reduce(Int64(0)) { $0 + $1.size }
                    Text("Total: \(FS.format(app.size + extra))").foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive) { model.confirmUninstall = true } label: {
                        Text("Uninstall").frame(width: 110)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .controlSize(.large)
                }
            }
            .padding(20)
            .confirmationDialog("Uninstall \(app.name)?", isPresented: $model.confirmUninstall) {
                Button("Uninstall", role: .destructive) { model.uninstall(app) }
            } message: {
                Text("The app and the selected leftover files will be moved to the Trash. The app will be quit first.")
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "xmark.app").font(.system(size: 44)).foregroundStyle(.secondary)
                Text(model.message.isEmpty ? "Pick an app to remove it completely." : model.message)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
        }
    }
}
