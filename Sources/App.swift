import SwiftUI
import AppKit

@main
struct MacSweepApp: App {
    @StateObject private var nav = NavModel()
    @StateObject private var updater = Updater()

    var body: some Scene {
        WindowGroup("MacSweep") {
            ContentView(nav: nav, updater: updater)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About MacSweep") { nav.showAbout = true }
                Button("Check for Updates…") { updater.check(manual: true) }
            }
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
    @Published var showAbout = false
}

struct ContentView: View {
    @ObservedObject var nav: NavModel
    @ObservedObject var updater: Updater
    @StateObject private var junk = JunkModel()
    @StateObject private var lens = SpaceLensModel()
    @StateObject private var large = LargeFilesModel()
    @StateObject private var dups = DuplicatesModel()
    @StateObject private var apps = UninstallerModel()
    @StateObject private var orphans = OrphanModel()
    @StateObject private var optimize = OptimizeModel()

    private var current: Pane { nav.pane ?? .smart }

    var body: some View {
        HStack(spacing: 0) {
            Sidebar(nav: nav, updater: updater)
                .frame(width: 230)
            Divider()
            VStack(spacing: 0) {
                PageHeader(pane: current)
                page
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(
                ZStack(alignment: .top) {
                    Color(nsColor: .windowBackgroundColor)
                    LinearGradient(colors: current.colors.map { $0.opacity(0.10) } + [Color.clear],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 260)
                }
                .ignoresSafeArea()
            )
        }
        .frame(minWidth: 1000, minHeight: 660)
        .onAppear { updater.start() }
        .sheet(isPresented: $nav.showAbout) {
            AboutView(version: updater.currentVersion) { nav.showAbout = false }
        }
    }

    @ViewBuilder private var page: some View {
        switch current {
        case .smart: SmartScanView(model: junk)
        case .lens: SpaceLensView(model: lens)
        case .large: LargeFilesView(model: large)
        case .duplicates: DuplicatesView(model: dups)
        case .uninstaller: UninstallerView(model: apps)
        case .leftovers: OrphansView(model: orphans)
        case .optimize: OptimizeView(model: optimize)
        }
    }
}

struct Sidebar: View {
    @ObservedObject var nav: NavModel
    @ObservedObject var updater: Updater
    private let sections = ["Cleanup", "My Clutter", "Applications", "Performance"]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text("MacSweep").font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("Free Mac cleaner").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 40)
            .padding(.bottom, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(sections, id: \.self) { sec in
                        Text(sec.uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 18)
                            .padding(.top, 12)
                            .padding(.bottom, 4)
                        ForEach(Pane.allCases.filter { $0.section == sec }) { p in
                            SidebarButton(pane: p, selected: (nav.pane ?? .smart) == p) {
                                nav.pane = p
                            }
                        }
                    }
                }
                .padding(.bottom, 10)
            }

            Spacer(minLength: 0)
            Divider()
            UpdateFooter(updater: updater, nav: nav)
        }
        .background(.regularMaterial)
    }
}

struct SidebarButton: View {
    let pane: Pane
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                IconTile(systemImage: pane.icon, gradient: pane.gradient, size: 24)
                Text(pane.rawValue)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                Spacer()
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.primary.opacity(0.09) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
    }
}

struct UpdateFooter: View {
    @ObservedObject var updater: Updater
    @ObservedObject var nav: NavModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                FS.openFullDiskAccessSettings()
            } label: {
                Label("Full Disk Access", systemImage: "lock.open")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Give MacSweep Full Disk Access so it can clean everything")

            if updater.updateAvailable, let v = updater.latestVersion {
                Button(updater.working ? "Updating…" : "Update to \(v)") { updater.install() }
                    .buttonStyle(GradientButtonStyle(colors: Pane.smart.colors))
                    .disabled(updater.working)
            }

            Button { nav.showAbout = true } label: {
                Text("Made with ♥ by Nirob Islam").font(.caption2).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            HStack(spacing: 6) {
                Text("Version \(updater.currentVersion)").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Menu {
                    Button("About MacSweep") { nav.showAbout = true }
                    Button("Check for Updates") { updater.check(manual: true) }
                    Toggle("Install updates automatically", isOn: $updater.autoInstall)
                } label: {
                    Image(systemName: "gearshape")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 22)
            }
            if !updater.status.isEmpty {
                Text(updater.status).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(14)
    }
}

// MARK: - Smart Scan

struct SmartScanView: View {
    @ObservedObject var model: JunkModel
    @StateObject private var stats = StatsModel()

    private var headline: String {
        if model.scanning { return "Looking for junk…" }
        if model.cleaning { return "Cleaning up…" }
        if let freed = model.lastCleaned {
            return freed > 0 ? "Freed \(FS.format(freed))" : "Your Mac is already clean"
        }
        return "Ready when you are"
    }

    private var subline: String {
        if model.scanning || model.cleaning { return "This takes a few seconds." }
        if model.lastCleaned != nil { return "Press Scan to check again." }
        return "Caches, logs, developer junk, old installers and more."
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 14) {
                RingStat(title: "Storage", icon: "internaldrive.fill", fraction: stats.diskFraction,
                         colors: [Color.cyan, Color.blue],
                         main: "\(FS.format(stats.diskFree)) free",
                         detail: "\(FS.format(stats.diskUsed)) of \(FS.format(stats.diskTotal)) used")
                RingStat(title: "Memory", icon: "memorychip", fraction: stats.ramFraction,
                         colors: [Color.purple, Color.pink],
                         main: "\(FS.formatMemory(stats.ramUsed)) used",
                         detail: stats.memoryDetail,
                         actionTitle: stats.freeingRAM ? "Freeing…" : "Free Up RAM",
                         action: { stats.freeRAM() })
                RingStat(title: "CPU", icon: "cpu", fraction: stats.cpu,
                         colors: [Color.orange, Color.red],
                         main: "\(Int((stats.cpu * 100).rounded()))% busy",
                         detail: "\(ProcessInfo.processInfo.activeProcessorCount) cores")
            }

            if model.categories.isEmpty || model.scanning || model.cleaning {
                Spacer()
                VStack(spacing: 16) {
                    GlowButton(title: model.scanning ? "" : (model.cleaning ? "" : "Scan"),
                               colors: Pane.smart.colors,
                               busy: model.scanning || model.cleaning,
                               size: 170) { model.scan() }
                    Text(headline).font(.system(size: 22, weight: .bold, design: .rounded))
                    Text(subline).foregroundStyle(.secondary)
                }
                Spacer()
            } else {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FS.format(model.selectedTotal))
                            .font(.system(size: 42, weight: .heavy, design: .rounded))
                            .foregroundStyle(Pane.smart.gradient)
                            .monospacedDigit()
                        Text("of junk selected to remove").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Rescan") { model.scan() }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    Button("Clean Now") { model.confirmClean = true }
                        .buttonStyle(GradientButtonStyle(colors: Pane.smart.colors))
                        .disabled(model.selectedTotal == 0)
                }
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach($model.categories) { $c in
                            Card { CategoryRow(category: $c) }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            if !model.message.isEmpty {
                HStack {
                    Text(model.message).font(.caption).foregroundStyle(.secondary)
                    Button("Open Settings") { FS.openFullDiskAccessSettings() }.controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 20)
        .confirmationDialog("Remove \(FS.format(model.selectedTotal)) of junk?", isPresented: $model.confirmClean) {
            Button("Clean Now", role: .destructive) { model.clean() }
        } message: {
            Text("Caches and logs are deleted right away (apps rebuild them). Installers and downloads go to the Trash.")
        }
    }
}

// MARK: - Live stats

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
    var memoryDetail: String {
        var t = "of \(FS.formatMemory(ramTotal))"
        if swapUsed > 0 { t += " · swap \(FS.formatMemory(swapUsed))" }
        return t
    }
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
                    .buttonStyle(GradientButtonStyle(colors: Pane.large.colors))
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
                .cardList()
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
        .pagePadding()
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
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filtered) { app in
                                Button { model.select(app) } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path))
                                            .resizable().frame(width: 30, height: 30)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(app.name).lineLimit(1)
                                            Text(app.size > 0 ? FS.format(app.size) : "…")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                    }
                                    .padding(.vertical, 5)
                                    .padding(.horizontal, 8)
                                    .contentShape(Rectangle())
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(model.selectedID == app.id ? Color.primary.opacity(0.09) : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                    }
                }
            }
            .frame(width: 300)

            Divider()

            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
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
                    .cardList()
                }
                Spacer(minLength: 0)
                HStack {
                    let extra = model.leftovers.filter { $0.selected }.reduce(Int64(0)) { $0 + $1.size }
                    Text("Total: \(FS.format(app.size + extra))").foregroundStyle(.secondary)
                    Spacer()
                    Button(role: .destructive) { model.confirmUninstall = true } label: {
                        Text("Uninstall").frame(width: 110)
                    }
                    .buttonStyle(GradientButtonStyle(colors: Pane.uninstaller.colors))
                    .tint(.red)
                    .controlSize(.large)
                }
            }
            .pagePadding()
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
