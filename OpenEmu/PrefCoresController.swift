// Copyright (c) 2020, OpenEmu Team
//
// Redistribution and use in source and binary forms, with or without
// modification, are permitted provided that the following conditions are met:
//     * Redistributions of source code must retain the above copyright
//       notice, this list of conditions and the following disclaimer.
//     * Redistributions in binary form must reproduce the above copyright
//       notice, this list of conditions and the following disclaimer in the
//       documentation and/or other materials provided with the distribution.
//     * Neither the name of the OpenEmu Team nor the
//       names of its contributors may be used to endorse or promote products
//       derived from this software without specific prior written permission.
//
// THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
// EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
// WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
// DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
// DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
// (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
// LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
// ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
// (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
// SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

import Cocoa
import OpenEmuKit
import OpenEmuBase

// MARK: - Column identifiers

private extension NSUserInterfaceItemIdentifier {
    static let systemColumn  = NSUserInterfaceItemIdentifier("systemColumn")
    static let coreColumn    = NSUserInterfaceItemIdentifier("coreColumn")
    static let versionColumn = NSUserInterfaceItemIdentifier("versionColumn")
    static let actionColumn  = NSUserInterfaceItemIdentifier("actionColumn")

    static let systemCell    = NSUserInterfaceItemIdentifier("systemCell")
    static let coreCell      = NSUserInterfaceItemIdentifier("coreCell")
    static let versionCell   = NSUserInterfaceItemIdentifier("versionCell")
    static let actionCell    = NSUserInterfaceItemIdentifier("actionCell")
}

// MARK: - RetroArch core model

private struct RetroArchCore {
    let coreName: String       // "mGBA"
    let displayName: String    // "mGBA (RetroArch)"
    let dylibURL: URL
    let systemIDs: [String]    // OE system identifiers
    let requiresHWRender: Bool // true → needs OpenGL/Vulkan context the bridge can't yet provide
    let requiredFilesBySystemID: [String: [[String: Any]]]

    var pluginName: String { "\(coreName)-RetroArch" }

    var bundleIdentifier: String {
        let plistURL = installedPluginURL.appendingPathComponent("Contents/Info.plist")
        if let data = try? Data(contentsOf: plistURL),
           let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
           let id = plist["CFBundleIdentifier"] as? String {
            return id
        }
        return "org.openemu.\(pluginName)"
    }

    var installedPluginURL: URL {
        let coresDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/OpenEmu/Cores")
        return coresDir.appendingPathComponent("\(pluginName).oecoreplugin")
    }

    var isPluginInstalled: Bool {
        FileManager.default.fileExists(atPath: installedPluginURL.path)
    }
}

// MARK: - Data model

private struct SystemEntry {
    let systemIdentifier: String
    let systemName: String
    var cores: [CoreDownload]
    var retroArchCores: [RetroArchCore] = []

    var activeCoreID: String? {
        get { UserDefaults.standard.string(forKey: "defaultCore.\(systemIdentifier)") }
        set { UserDefaults.standard.set(newValue, forKey: "defaultCore.\(systemIdentifier)") }
    }

    var activeCore: CoreDownload? {
        let id = activeCoreID ?? ""
        if let match = cores.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(id) == .orderedSame }) {
            return match
        }
        // Don't fall back if the active selection is a RetroArch core.
        if retroArchCores.contains(where: { $0.bundleIdentifier.caseInsensitiveCompare(id) == .orderedSame }) {
            return nil
        }
        return cores.first(where: { !$0.canBeInstalled }) ?? cores.first
    }

    var activeRetroArchCore: RetroArchCore? {
        let id = activeCoreID ?? ""
        return retroArchCores.first(where: { $0.bundleIdentifier.caseInsensitiveCompare(id) == .orderedSame })
    }

    var hasMultipleCoreOptions: Bool { (cores.count + retroArchCores.count) > 1 }
}

// MARK: - Controller

final class PrefCoresController: NSViewController {

    private var tableView: NSTableView!
    private var scrollView: NSScrollView!
    private var warningBanner: NSTextField!
    private var updateBanner: NSTextField!

    private var entries: [SystemEntry] = []
    private var coreListObservation: NSKeyValueObservation?

    override func loadView() {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers  = true
        scroll.scrollerStyle       = .overlay
        scroll.borderType = .bezelBorder

        let table = NSTableView()
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 44
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.cornerView = nil
        table.delegate   = self
        table.dataSource = self

        let columns: [(NSUserInterfaceItemIdentifier, String, CGFloat, CGFloat, CGFloat)] = [
            (.systemColumn,  NSLocalizedString("System",      comment: "Cores prefs column"), 180, 120, 260),
            (.coreColumn,    NSLocalizedString("Core",        comment: "Cores prefs column"), 160, 100, 240),
            (.versionColumn, NSLocalizedString("Version",     comment: "Cores prefs column"), 110,  80, 150),
            (.actionColumn,  "Select Core",                                                   160, 120, 10000),
        ]

        for (ident, title, width, minW, maxW) in columns {
            let col = NSTableColumn(identifier: ident)
            col.headerCell.title = title
            col.width    = width
            col.minWidth = minW
            col.maxWidth = maxW
            col.resizingMask = .userResizingMask
            table.addTableColumn(col)
        }

        table.autoresizingMask = [.width]
        scroll.documentView = table
        self.tableView  = table
        self.scrollView = scroll

        let warning = NSTextField(wrappingLabelWithString: "")
        warning.textColor = .systemOrange
        warning.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        warning.isHidden = true
        self.warningBanner = warning

        let updates = NSTextField(wrappingLabelWithString: "")
        updates.textColor = .systemBlue
        updates.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        updates.isHidden = true
        self.updateBanner = updates

        let checkUpdatesButton = NSButton(
            title: NSLocalizedString("Check for Updates", comment: "Cores preferences button"),
            target: self,
            action: #selector(checkForUpdatesClicked(_:))
        )
        checkUpdatesButton.bezelStyle = .rounded
        checkUpdatesButton.toolTip = NSLocalizedString("Check all cores for available updates", comment: "Cores preferences button tooltip")

        // NSStackView collapses hidden views to zero height automatically,
        // so the table fills the full space when no collision banner is shown.
        let stack = NSStackView(views: [warning, updates, checkUpdatesButton, scroll])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.distribution = .fill
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 0, right: 8)
        self.view = stack
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        tableView.sizeLastColumnToFit()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        coreListObservation = CoreUpdater.shared.observe(\CoreUpdater.coreList) { [weak self] _, _ in
            self?.rebuildEntries()
        }

        rebuildEntries()

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            self?.rebuildEntries()
        }
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        CoreUpdater.shared.checkForNewCores()
        CoreUpdater.shared.checkForUpdates()
    }

    // MARK: - Data

    private func rebuildEntries() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let allRetroArch = self.scanRetroArchCores()
            DispatchQueue.main.async { [weak self] in
                self?.applyEntries(retroArchCores: allRetroArch)
            }
        }
    }

    private func applyEntries(retroArchCores allRetroArch: [RetroArchCore]) {
        let collisions = OECorePlugin.collidingBundleIdentifiers
        if collisions.isEmpty {
            warningBanner.isHidden = true
        } else {
            let names = collisions.sorted().joined(separator: ", ")
            warningBanner.stringValue = "⚠ Duplicate core bundles detected: \(names). Open ~/Library/Application Support/OpenEmu/Cores/ and remove the extra copy of each affected core."
            warningBanner.isHidden = false
        }

        let availableUpdates = CoreUpdater.shared.coreList
            .filter { $0.hasUpdate }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        if availableUpdates.isEmpty {
            updateBanner.isHidden = true
        } else {
            let names = availableUpdates.map { core in
                let version = core.appcastItem?.version ?? "?"
                return "\(core.name) (\(version))"
            }.joined(separator: ", ")
            updateBanner.stringValue = String(
                format: NSLocalizedString(
                    "%d core update(s) available: %@",
                    comment: "Cores preferences update notice"),
                availableUpdates.count,
                names)
            updateBanner.isHidden = false
        }
        var map: [String: (name: String, cores: [CoreDownload])] = [:]
        var bundledCores: [CoreDownload] = []
        if let builtInPluginsURL = Bundle.main.builtInPlugInsURL {
            bundledCores = OECorePlugin.allPlugins
                .filter { $0.url.isSubpath(of: builtInPluginsURL) }
                // The native FBNeo core is the canonical FinalBurn option in
                // Preferences. Keep the bundled RetroArch variant available
                // to the runtime, but do not present it as a duplicate core.
                .filter { $0.bundleIdentifier.caseInsensitiveCompare("org.openemu.FinalBurn Neo-RetroArch") != .orderedSame }
                .map { CoreDownload(plugin: $0) }
        }

        var availableCores = CoreUpdater.shared.coreList
            .filter { !$0.bundleIdentifier.hasSuffix("-RetroArch") }
        for bundledCore in bundledCores
            where !availableCores.contains(where: { $0.bundleIdentifier == bundledCore.bundleIdentifier })
        {
            availableCores.append(bundledCore)
        }

        for core in availableCores {
            for sysID in core.systemIdentifiers {
                guard !OEDBSystem.isHiddenSystemIdentifier(sysID) else { continue }
                // Keep Neo Geo limited to the tested FBNeo core and Geolith.
                // Other arcade cores remain available from the Arcade entry.
                let isFBNeo = core.name.localizedCaseInsensitiveContains("fbneo") ||
                    core.name.localizedCaseInsensitiveContains("finalburn neo")
                let isGeolith = core.name.localizedCaseInsensitiveContains("geolith")
                if sysID == "openemu.system.neogeo",
                   !isFBNeo,
                   !isGeolith {
                    continue
                }
                // Look up the display name fresh from OESystemPlugin at rebuild time.
                // core.systemNames is populated at CoreUpdater init before all system plugins
                // load, so index-matched names are unreliable for multi-system cores.
                let liveName = OESystemPlugin.systemPlugin(forIdentifier: sysID)?.systemName ?? sysID
                let sysName  = displayName(for: sysID, fallback: liveName)
                if map[sysID] == nil { map[sysID] = (name: sysName, cores: []) }
                if !map[sysID]!.cores.contains(where: { $0.bundleIdentifier == core.bundleIdentifier }) {
                    map[sysID]!.cores.append(core)
                }
            }
        }

        entries = map.map { sysID, value in
            var entry = SystemEntry(
                systemIdentifier: sysID,
                systemName: value.name,
                cores: value.cores.sorted { $0.name < $1.name }
            )
            let hasBundledFinalBurnNeo = sysID == "openemu.system.arcade" && value.cores.contains { core in
                core.name.localizedCaseInsensitiveContains("fbneo") ||
                    core.name.localizedCaseInsensitiveContains("finalburn neo")
            }
            let retroArchForSystem = allRetroArch.filter { raCore in
                guard raCore.systemIDs.contains(sysID) else { return false }

                // The bundled Azahar is the supported 3DS core. Do not show
                // the same engine again as an unsupported RetroArch option.
                if sysID == "openemu.system.3ds",
                   value.cores.contains(where: { $0.name.localizedCaseInsensitiveContains("azahar") }),
                   raCore.coreName.localizedCaseInsensitiveContains("azahar") {
                    return false
                }

                // Neo Geo has the bundled FBNeo and Geolith cores. Do not list
                // generic RetroArch alternatives here; they appear as duplicate
                // FinalBurn Neo / Geolith entries in Preferences.
                if sysID == "openemu.system.neogeo" {
                    return false
                }

                if sysID == "openemu.system.arcade" {
                    let name = raCore.coreName.lowercased()
                    // FBNeo is already bundled natively and must not appear a
                    // second time as the RetroArch variant.
                    if name.contains("finalburn neo") || name.contains("fbneo") {
                        return false
                    }
                    // The bundled FBNeo plugin is the canonical Arcade entry.
                    // Do not show a second RetroArch FinalBurn Neo option beside it.
                    if hasBundledFinalBurnNeo &&
                        (name.contains("finalburn neo") || name.contains("fbneo")) {
                        return false
                    }
                    if (name.contains("finalburn neo") || name.contains("fbneo")) &&
                        (name.contains("neogeo") || name.contains("neo geo")) {
                        return false
                    }
                }

                // MAME 2003 is an official OpenEmu core for Arcade. Do not show
                // a second RetroArch entry for the same 0.78 core, otherwise the
                // picker presents duplicate choices and can save the wrong one.
                let normalizedRAName = raCore.coreName
                    .lowercased()
                    .filter { $0.isLetter || $0.isNumber }
                let isMAME2003 = normalizedRAName.contains("mame2003")
                let isMAME2010 = normalizedRAName.contains("mame2010")
                let hasOfficialMAME2003 = value.cores.contains { core in
                    let normalizedName = core.name
                        .lowercased()
                        .filter { $0.isLetter || $0.isNumber }
                    return normalizedName.contains("mame2003")
                }
                let hasOfficialMAME2010 = value.cores.contains { core in
                    let normalizedName = core.name
                        .lowercased()
                        .filter { $0.isLetter || $0.isNumber }
                    return normalizedName.contains("mame2010")
                }
                return !(isMAME2003 && hasOfficialMAME2003) &&
                    !(isMAME2010 && hasOfficialMAME2010)
            }
            entry.retroArchCores = deduplicatedRetroArchCores(retroArchForSystem)
            return entry
        }
        .sorted { $0.systemName < $1.systemName }

        // Add rows for systems that only exist via RA cores (installed or not).
        // Group all RA cores for the same sysID into one row.
        var extraMap: [String: [RetroArchCore]] = [:]
        for raCore in allRetroArch {
            for sysID in raCore.systemIDs where !OEDBSystem.isHiddenSystemIdentifier(sysID) && !entries.contains(where: { $0.systemIdentifier == sysID }) {
                extraMap[sysID, default: []].append(raCore)
            }
        }
        for (sysID, raCores) in extraMap {
            var entry = SystemEntry(systemIdentifier: sysID, systemName: displayName(for: sysID, fallback: sysID), cores: [])
            entry.retroArchCores = deduplicatedRetroArchCores(raCores)
            entries.append(entry)
        }

        entries.sort { $0.systemName < $1.systemName }
        tableView.reloadData()
    }

    private func deduplicatedRetroArchCores(_ cores: [RetroArchCore]) -> [RetroArchCore] {
        var seen: [String: RetroArchCore] = [:]
        for core in cores {
            if let existing = seen[core.displayName] {
                // Prefer the installed variant over an uninstalled duplicate
                if core.isPluginInstalled && !existing.isPluginInstalled {
                    seen[core.displayName] = core
                }
            } else {
                seen[core.displayName] = core
            }
        }
        return seen.values.sorted { $0.displayName < $1.displayName }
    }

    private func displayName(for sysID: String, fallback: String) -> String {
        // OpenEmu models Game Boy and Game Boy Color as one system (openemu.system.gb);
        // Gambatte handles both. Make the dual coverage explicit in the UI.
        if sysID == "openemu.system.gb" { return "Game Boy / Game Boy Color" }
        if sysID == "openemu.system.3ds" { return "3DS" }
        guard fallback == sysID else { return fallback }
        let last = sysID.components(separatedBy: ".").last ?? sysID
        return last
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private func coreDisplayName(_ core: CoreDownload, systemIdentifier: String) -> String {
        guard systemIdentifier == "openemu.system.arcade" else { return core.name }
        if core.name.localizedCaseInsensitiveContains("fbneo") ||
            core.name.localizedCaseInsensitiveContains("finalburn neo") {
            return "FinalBurn Neo"
        }
        return core.name
            .replacingOccurrences(of: " (RetroArch)", with: "")
            .replacingOccurrences(of: "MAME 2003 (0.78)", with: "MAME 2003 (ROMSet 0.78)")
    }

    // MARK: - Actions

    @objc private func checkForUpdatesClicked(_ sender: NSButton) {
        CoreUpdater.shared.checkForNewCores()
        CoreUpdater.shared.checkForUpdates()
    }

    @objc private func actionMenuSelected(_ sender: NSMenuItem) {
        guard let info = sender.representedObject as? (row: Int, kind: ActionKind) else { return }
        let row = info.row
        guard row < entries.count else { return }

        switch info.kind {

        case .selectCore(let bundleID):
            entries[row].activeCoreID = bundleID
            tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet([1, 2, 3]))

        case .install, .update:
            guard let core = entries[row].activeCore else { return }
            CoreUpdater.shared.installCoreInBackgroundUserInitiated(core)

        case .check:
            CoreUpdater.shared.checkForNewCores()
            CoreUpdater.shared.checkForUpdates()

        case .revert:
            guard let core = entries[row].activeCore else { return }
            confirmRevert(core: core)

        case .addRetroArch(let raCore):
            entries[row].activeCoreID = raCore.bundleIdentifier
            tableView.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet([1, 2, 3]))
            if !raCore.isPluginInstalled {
                installRetroArchPlugin(raCore) { [weak self] error in
                    DispatchQueue.main.async {
                        if let error = error {
                            NSApp.presentError(error)
                        } else {
                            self?.enableSystems(for: raCore.systemIDs)
                            self?.rebuildEntries()
                        }
                    }
                }
            } else {
                // Plugin already on disk — ensure the system is visible without a restart.
                enableSystems(for: raCore.systemIDs)
            }
        }
    }

    private func confirmRevert(core: CoreDownload) {
        let alert = NSAlert()
        alert.messageText     = NSLocalizedString("Revert to previous version?", comment: "")
        alert.informativeText = String(
            format: NSLocalizedString("Are you sure you want to revert '%@' to the previous version?", comment: ""),
            core.name)
        alert.addButton(withTitle: NSLocalizedString("Revert", comment: ""))
        alert.addButton(withTitle: NSLocalizedString("Cancel", comment: ""))
        alert.beginSheetModal(for: view.window!) { response in
            guard response == .alertFirstButtonReturn else { return }
            CoreUpdater.shared.revertCore(bundleID: core.bundleIdentifier) { error in
                DispatchQueue.main.async {
                    if let error = error { NSApp.presentError(error) }
                    else { self.rebuildEntries() }
                }
            }
        }
    }
}

// MARK: - ActionKind

private enum ActionKind {
    case selectCore(bundleID: String)
    case install, update, check, revert
    case addRetroArch(RetroArchCore)
}

// MARK: - NSTableViewDataSource

extension PrefCoresController: NSTableViewDataSource {
    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }
    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? { nil }
}

// MARK: - NSTableViewDelegate

extension PrefCoresController: NSTableViewDelegate {

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat { 44 }
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < entries.count else { return nil }
        let entry = entries[row]
        let ident = tableColumn!.identifier

        switch ident {

        case .systemColumn:
            let cell = makeTextCell(.systemCell)
            cell.textField?.stringValue = entry.systemName
            cell.textField?.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
            cell.textField?.textColor = .labelColor
            return cell

        case .coreColumn:
            let cell = makeTextCell(.coreCell)
            if let ra = entry.activeRetroArchCore {
                cell.textField?.stringValue = ra.displayName
                cell.textField?.textColor = .secondaryLabelColor
            } else if let core = entry.activeCore {
                let supportsRA = OECorePlugin
                    .corePlugin(bundleIdentifier: core.bundleIdentifier)?
                    .supportsRetroAchievements(forSystemIdentifier: entry.systemIdentifier) ?? false
                let name = coreDisplayName(core, systemIdentifier: entry.systemIdentifier)
                cell.textField?.stringValue = supportsRA ? "\(name) 🏆" : name
                cell.textField?.textColor = .labelColor
                cell.toolTip = supportsRA
                    ? NSLocalizedString("This core supports RetroAchievements for this system.",
                                        comment: "Tooltip for the trophy badge in the cores preferences list")
                    : nil
            } else {
                cell.textField?.stringValue = NSLocalizedString("None", comment: "")
                cell.textField?.textColor = .tertiaryLabelColor
            }
            return cell

        case .versionColumn:
            let cell = makeTextCell(.versionCell)
            if let core = entry.activeCore {
                let cur = core.version.isEmpty ? "—" : core.version
                let lat = core.appcastItem?.version ?? cur
                let isAzahar = core.bundleIdentifier.caseInsensitiveCompare("org.openemu.Azahar") == .orderedSame
                cell.textField?.stringValue = isAzahar && lat == cur
                    ? "Ver: \(cur)"
                    : "Ver: \(cur)\nLat: \(lat)"
            } else if entry.activeRetroArchCore != nil {
                cell.textField?.stringValue = "RetroArch"
            } else {
                cell.textField?.stringValue = "—"
            }
            cell.textField?.textColor = .secondaryLabelColor
            cell.textField?.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            return cell

        case .actionColumn:
            return makeActionCell(for: entry, row: row)

        default:
            return nil
        }
    }

    // MARK: - Cell builders

    private func makeTextCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = identifier
        let tf = NSTextField(labelWithString: "")
        tf.translatesAutoresizingMaskIntoConstraints = false
        tf.maximumNumberOfLines = 2
        tf.lineBreakMode = .byWordWrapping
        cell.addSubview(tf)
        cell.textField = tf
        NSLayoutConstraint.activate([
            tf.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            tf.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            tf.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func makeActionCell(for entry: SystemEntry, row: Int) -> NSView {
        let cell  = NSTableCellView()
        cell.identifier = .actionCell

        let popup = NSPopUpButton(frame: .zero, pullsDown: true)
        popup.bezelStyle  = .rounded
        popup.controlSize = .small
        popup.font        = NSFont.systemFont(ofSize: NSFont.systemFontSize(for: .small))
        popup.translatesAutoresizingMaskIntoConstraints = false

        let menu   = NSMenu()
        let active = entry.activeCore
        let activeRA = entry.activeRetroArchCore

        // ── Manage installed core ────────────────────────────────────────────
        if let core = active {
            let mgmt: NSMenuItem
            if core.isDownloading {
                mgmt = disabledItem("Downloading…")
            } else if core.canBeInstalled && core.appcastItem == nil {
                mgmt = disabledItem(NSLocalizedString("Unavailable", comment: ""))
            } else if core.canBeInstalled {
                mgmt = makeItem(NSLocalizedString("Install", comment: ""), row: row, kind: .install)
            } else if core.hasUpdate {
                mgmt = makeItem(NSLocalizedString("Update Available", comment: ""), row: row, kind: .update)
            } else if CoreUpdater.shared.hasBackup(bundleID: core.bundleIdentifier) {
                mgmt = makeItem(NSLocalizedString("Revert", comment: ""), row: row, kind: .revert)
            } else {
                mgmt = makeItem(NSLocalizedString("Check for Update", comment: ""), row: row, kind: .check)
            }
            menu.addItem(mgmt)
        } else if activeRA == nil {
            menu.addItem(disabledItem(NSLocalizedString("No Core", comment: "")))
        }

        // ── Official core picker ─────────────────────────────────────────────
        if entry.hasMultipleCoreOptions {
            if !menu.items.isEmpty { menu.addItem(.separator()) }

            let activeID = entry.activeCoreID
            for core in entry.cores {
                let supportsRA = OECorePlugin
                    .corePlugin(bundleIdentifier: core.bundleIdentifier)?
                    .supportsRetroAchievements(forSystemIdentifier: entry.systemIdentifier) ?? false
                let name = coreDisplayName(core, systemIdentifier: entry.systemIdentifier)
                let itemTitle = supportsRA ? "\(name) 🏆" : name
                let item = makeItem(itemTitle, row: row, kind: .selectCore(bundleID: core.bundleIdentifier))
                item.state = core.bundleIdentifier.caseInsensitiveCompare(activeID ?? "") == .orderedSame ? .on : .off
                menu.addItem(item)
            }

            // ── RetroArch cores ──────────────────────────────────────────────
            if !entry.retroArchCores.isEmpty {
                menu.addItem(.separator())

                for raCore in entry.retroArchCores {
                    var label = raCore.isPluginInstalled ? raCore.displayName : "Add \(raCore.displayName)"
                    if raCore.requiresHWRender { label += " — not yet supported" }
                    let item  = makeItem(label, row: row, kind: .addRetroArch(raCore))
                    item.state = raCore.bundleIdentifier.caseInsensitiveCompare(activeID ?? "") == .orderedSame ? .on : .off
                    menu.addItem(item)
                }
            }
        } else if !entry.retroArchCores.isEmpty && entry.cores.isEmpty {
            // Only RetroArch options exist for this system.
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            let activeID = entry.activeCoreID
            for raCore in entry.retroArchCores {
                var label = raCore.isPluginInstalled ? raCore.displayName : "Add \(raCore.displayName)"
                if raCore.requiresHWRender { label += " — not yet supported" }
                let item  = makeItem(label, row: row, kind: .addRetroArch(raCore))
                item.state = raCore.bundleIdentifier.caseInsensitiveCompare(activeID ?? "") == .orderedSame ? .on : .off
                menu.addItem(item)
            }
        }

        // Title item (index 0 of a pull-down is the button label)
        let titleLabel: String
        if let ra = activeRA {
            titleLabel = ra.displayName
        } else if let core = active {
            if core.isDownloading {
                titleLabel = "Downloading…"
            } else if core.canBeInstalled {
                titleLabel = "Install \(coreDisplayName(core, systemIdentifier: entry.systemIdentifier))"
            } else if core.hasUpdate {
                titleLabel = "⬆ \(coreDisplayName(core, systemIdentifier: entry.systemIdentifier))"
            } else {
                let supportsRA = OECorePlugin
                    .corePlugin(bundleIdentifier: core.bundleIdentifier)?
                    .supportsRetroAchievements(forSystemIdentifier: entry.systemIdentifier) ?? false
                let name = coreDisplayName(core, systemIdentifier: entry.systemIdentifier)
                titleLabel = supportsRA ? "\(name) 🏆" : name
            }
        } else {
            titleLabel = NSLocalizedString("No Core", comment: "")
        }
        menu.insertItem(NSMenuItem(title: titleLabel, action: nil, keyEquivalent: ""), at: 0)

        popup.menu = menu
        popup.selectItem(at: 0)

        cell.addSubview(popup)
        NSLayoutConstraint.activate([
            popup.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            popup.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -4),
            popup.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func makeItem(_ title: String, row: Int, kind: ActionKind) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(actionMenuSelected(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = (row: row, kind: kind)
        return item
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }
}

// MARK: - RetroArch scanner

extension PrefCoresController {

    // Maps upstream RetroArch `.info` `systemid` values to OE system identifiers.
    // Note: many upstream `systemid`s (commodore_c128, commodore_vic20, commodore_plus4,
    // commodore_pet, commodore_cbm2, commodore_cbm5x0, commodore_c64_supercpu,
    // commodore_c64dtv, atari_st, apple_ii, mac68k, dos, pc_88, pc_98, scummvm,
    // 3ds, xbox, model3, mess, etc.) are intentionally absent because OE has no
    // SystemPlugin for those systems — silently dropping them is correct.
    private static let systemIDMap: [String: [String]] = [
        // Nintendo
        "game_boy_advance":      ["openemu.system.gba"],
        "game_boy":              ["openemu.system.gb"],   // GBC ROMs use the GB system in OE
        "super_nes":             ["openemu.system.snes"],
        "nes":                   ["openemu.system.nes"],
        "nintendo_64":           ["openemu.system.n64"],
        "nds":                   ["openemu.system.nds"],  // OE uses "nds", not "ds"
        "nintendo_ds":           ["openemu.system.nds"],
        "3ds":                   ["openemu.system.3ds"],
        "gamecube":              ["openemu.system.gc", "openemu.system.wii"],  // Dolphin handles both
        "wii":                   ["openemu.system.wii"],
        "virtual_boy":           ["openemu.system.vb"],
        // TODO: "game_and_watch" — no SystemPlugin for Game & Watch in OE; leaving
        // it unmapped until that plugin lands so the install doesn't silently fail.
        // Sony
        "playstation":           ["openemu.system.psx"],
        "playstation_2":         ["openemu.system.ps2"],
        "playstation2":          ["openemu.system.ps2"],  // alternate spelling used by some cores
        "playstation_portable":  ["openemu.system.psp"],
        // Sega
        "dreamcast":             ["openemu.system.dc"],
        "sega_genesis":          ["openemu.system.sg"],   // OE uses "sg", not "genesis"
        "sega_mega_drive":       ["openemu.system.sg"],
        "mega_drive":            ["openemu.system.sg"],   // used by Genesis Plus GX, BlastEm, PicoDrive
        "sega_game_gear":        ["openemu.system.gg"],
        "game_gear":             ["openemu.system.gg"],
        "sega_master_system":    ["openemu.system.sms"],
        "master_system":         ["openemu.system.sms"],  // used by Gearsystem, SMS Plus GX
        "sega_saturn":           ["openemu.system.saturn"],
        "sega_cd":               ["openemu.system.scd"],
        "mega_cd":               ["openemu.system.scd"],  // alternate name used by some cores
        "sg-1000":               ["openemu.system.sg1000"],
        // Atari
        "atari_2600":            ["openemu.system.2600"],
        "atari_5200":            ["openemu.system.5200"],
        "atari_7800":            ["openemu.system.7800"],
        "atari_lynx":            ["openemu.system.lynx"],
        "lynx":                  ["openemu.system.lynx"],
        "atari_jaguar":          ["openemu.system.jaguar"],  // used by Virtual Jaguar RA
        "jaguar":                ["openemu.system.jaguar"],
        // NEC
        "pc_engine":             ["openemu.system.pce"],
        "pc_engine_cd":          ["openemu.system.pcecd"],
        "pc_fx":                 ["openemu.system.pcfx"],   // Beetle PC-FX
        // SNK
        "neogeo":                ["openemu.system.neogeo"],
        "neo_geo":               ["openemu.system.neogeo"],
        "neo_geo_pocket":        ["openemu.system.ngp"],
        "neo_geo_pocket_color":  ["openemu.system.ngp"],
        // Bandai
        "wonderswan":            ["openemu.system.ws"],
        "wonderswan_color":      ["openemu.system.ws"],
        // Other consoles
        "3do":                   ["openemu.system.3do"],
        "colecovision":          ["openemu.system.colecovision"],
        "intellivision":         ["openemu.system.intellivision"],
        "intv":                  ["openemu.system.intellivision"],  // alternate spelling used by some cores
        "odyssey2":              ["openemu.system.odyssey2"],
        "supervision":           ["openemu.system.sv"],
        "vectrex":               ["openemu.system.vectrex"],
        // Home computers
        "msx":                   ["openemu.system.msx"],
        // TODO: "amiga" / "commodore_amiga" — no SystemPlugin for Amiga in OE;
        // leaving unmapped (PUAE, Amiberry) until that plugin lands so the
        // install doesn't silently fail with no plugin to register against.
        // Arcade
        "arcade":                ["openemu.system.arcade"],
        "fb_alpha":              ["openemu.system.arcade"],
        "fbneo":                 ["openemu.system.arcade", "openemu.system.neogeo"],
        "mame":                  ["openemu.system.arcade"],
    ]

    /// Read-only view of the upstream-RA `systemid` → OE system identifier map,
    /// for the startup inventory diagnostic in AppDelegate.
    static var retroArchSystemIDMap: [String: [String]] { systemIDMap }

    private func cleanRetroArchDisplayName(_ name: String, systemIDs: [String]) -> String {
        guard systemIDs.contains("openemu.system.arcade") else {
            return "\(name) (RetroArch)"
        }

        let normalized = name.lowercased()
        if normalized.contains("finalburn neo") {
            if normalized.contains("neogeo") || normalized.contains("neo geo") {
                return "FinalBurn Neo (Neo Geo)"
            }
            return "FinalBurn Neo"
        }
        return name
            .replacingOccurrences(of: " (RetroArch)", with: "")
            .replacingOccurrences(of: "MAME 2003 (0.78)", with: "MAME 2003 (ROMSet 0.78)")
    }

    private func scanRetroArchCores() -> [RetroArchCore] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let coresDir = home.appendingPathComponent("Library/Application Support/RetroArch/cores")
        let infoDir  = home.appendingPathComponent("Library/Application Support/RetroArch/info")

        guard let files = try? fm.contentsOfDirectory(at: coresDir, includingPropertiesForKeys: nil) else {
            return []
        }

        return files
            .filter { $0.lastPathComponent.hasSuffix("_libretro.dylib") }
            .compactMap { dylib -> RetroArchCore? in
                let stem    = dylib.deletingPathExtension().lastPathComponent  // e.g. "mgba_libretro"
                let infoURL = infoDir.appendingPathComponent("\(stem).info")
                guard let parsed = parseInfoFile(at: infoURL) else { return nil }
                let sysIDs = parsed.systemIDs
                guard !sysIDs.isEmpty else { return nil }
                return RetroArchCore(
                    coreName:         parsed.coreName,
                    displayName:      self.cleanRetroArchDisplayName(parsed.coreName, systemIDs: sysIDs),
                    dylibURL:         dylib,
                    systemIDs:        sysIDs,
                    requiresHWRender: parsed.requiresHWRender,
                    requiredFilesBySystemID: parsed.requiredFilesBySystemID
                )
            }
            .sorted { $0.displayName < $1.displayName }
    }

    private func parseInfoFile(at url: URL) -> (coreName: String, systemIDs: [String], requiresHWRender: Bool, requiredFilesBySystemID: [String: [[String: Any]]])? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var coreName: String?
        var systemID: String?
        var hwRender = false
        for line in text.components(separatedBy: .newlines) {
            let parts = line.components(separatedBy: "=")
            guard parts.count >= 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let val = parts[1...].joined(separator: "=")
                .trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            switch key {
            case "corename": coreName = val
            case "systemid": systemID = val
            case "hw_render": hwRender = (val.lowercased() == "true")
            default: break
            }
        }
        guard let name = coreName, let sid = systemID else { return nil }
        var systemIDs = Self.systemIDMap[sid] ?? []

        // FBNeo reports itself as an arcade core in some releases. Expose it
        // in the dedicated Neo Geo library as well, while retaining Arcade.
        let isFBNeo = name.localizedCaseInsensitiveContains("finalburn neo") ||
            name.localizedCaseInsensitiveContains("fbneo")
        let isGeolith = name.localizedCaseInsensitiveContains("geolith")
        if (isFBNeo || isGeolith),
           !systemIDs.contains("openemu.system.neogeo") {
            systemIDs.append("openemu.system.neogeo")
        }

        var requiredFilesBySystemID: [String: [[String: Any]]] = [:]
        if isFBNeo, systemIDs.contains("openemu.system.neogeo") {
            requiredFilesBySystemID["openemu.system.neogeo"] = [[
                "Name": "neogeo.zip",
                "Description": "Neo Geo BIOS (FBNeo)",
                "Optional": false,
                "AllowAnyChecksum": true,
                "RelativePath": "fbneo/neogeo.zip",
            ]]
        } else if isGeolith, systemIDs.contains("openemu.system.neogeo") {
            requiredFilesBySystemID["openemu.system.neogeo"] = BIOSFile.geolithBIOSRequiredFiles
        }

        return (name, systemIDs, hwRender, requiredFilesBySystemID)
    }

    // MARK: - Plugin installation

    /// Ensures the `OEDBSystem` for each system identifier is created and enabled, then posts
    /// `OEDBSystemAvailabilityDidChange` so the sidebar and Library pane refresh immediately.
    private func enableSystems(for systemIDs: [String]) {
        guard let context = OELibraryDatabase.default?.mainThreadContext else { return }
        var changed = false
        for sysID in systemIDs {
            guard let plugin = OESystemPlugin.systemPlugin(forIdentifier: sysID) else { continue }
            let system = OEDBSystem.system(for: plugin, in: context)
            // Only auto-enable when the system has never been explicitly configured.
            // If the user deliberately disabled it, respect that choice.
            if system.isEnabledByDefault {
                system.isEnabled = true
                changed = true
            } else if system.isEnabled {
                // Already enabled — just fire the notification so the sidebar refreshes
                // after OECorePlugin.allPlugins gained the new core.
                NotificationCenter.default.post(name: .OEDBSystemAvailabilityDidChange, object: system)
            }
        }
        if changed {
            try? context.save()
        }
    }

    private func installRetroArchPlugin(_ core: RetroArchCore, completion: @escaping (Error?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try self._createPlugin(core)
                // Register the freshly-created bundle in OECorePlugin.allPlugins
                // so pickers (right-click "Play With…", launch dialog) see it
                // immediately instead of after the user restarts OpenEmu.
                _ = try? OECorePlugin.plugin(bundleAtURL: core.installedPluginURL)
                completion(nil)
            } catch {
                completion(error)
            }
        }
    }

    private func _createPlugin(_ core: RetroArchCore) throws {
        let fm      = FileManager.default
        let plugin  = core.installedPluginURL
        guard !fm.fileExists(atPath: plugin.path) else { return }

        let macOSDir  = plugin.appendingPathComponent("Contents/MacOS")
        let plistURL  = plugin.appendingPathComponent("Contents/Info.plist")
        try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)

        // Source the stub executable from the canonical bridge bundle inside
        // OpenEmu.app/Contents/Resources/. Falls back to scanning installed
        // native cores only if the bundle hasn't been wired into the app yet
        // (transition-period safety; remove the fallback once shipping).
        let bridgeBin: URL
        if let bundled = bundledBridgeExecutableURL() {
            bridgeBin = bundled
        } else if let template = findTemplateBinary() {
            bridgeBin = template
        } else {
            throw NSError(domain: "OpenEmu", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "No bridge bundle or installed OpenEmu core found to seed the plugin executable."
            ])
        }
        let binaryURL = macOSDir.appendingPathComponent(core.pluginName)
        try fm.copyItem(at: bridgeBin, to: binaryURL)

        // Write Info.plist. OEBridgeVersion stamps the stub with the translator
        // version it ships against so the app can refresh stale stubs on launch.
        let plist: [String: Any] = [
            "CFBundleDevelopmentRegion": "English",
            "CFBundleExecutable":        core.pluginName,
            "CFBundleIdentifier":        "org.openemu.\(core.pluginName)",
            "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleName":              core.displayName,
            "CFBundlePackageType":       "BNDL",
            "CFBundleShortVersionString":"1.0",
            "CFBundleVersion":           "1",
            "NSPrincipalClass":          "OEGameCoreController",
            "OEGameCoreClass":           "OELibretroCoreTranslator",
            "OELibretroCorePath":        core.dylibURL.path,
            "OEGameCoreName":            core.displayName,
            "OESystemIdentifiers":       core.systemIDs,
            "OEGameCorePlayerCount":     "2",
            "OEBridgeVersion":           OELibretroBridgeVersion,
            "OEGameCoreOptions":         core.requiredFilesBySystemID.mapValues { files in
                [
                    "OEGameCoreRequiresFiles": true,
                    "OERequiredFiles": files,
                ]
            },
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: plistURL)

        // Ad-hoc codesign
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        task.arguments     = ["--force", "--sign", "-", plugin.path]
        try task.run()
        task.waitUntilExit()
    }

    /// URL of the bridge plugin bundle shipped inside OpenEmu.app/Contents/PlugIns/,
    /// or nil if it hasn't been built into this app (e.g. older build before the
    /// bridge target landed). Lives in PlugIns rather than Resources because
    /// Xcode's modern build system rejects copy-from-built-product into Resources
    /// as a dependency cycle when the destination is being processed by the
    /// app target's "Update Info.plist" run-script phase.
    static func bundledBridgePluginURL() -> URL? {
        let url = Bundle.main.bundleURL
            .appendingPathComponent("Contents/PlugIns/OpenEmuLibretroBridge.oecoreplugin")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func bundledBridgeExecutableURL() -> URL? {
        guard let plugin = Self.bundledBridgePluginURL() else { return nil }
        let exe = plugin.appendingPathComponent("Contents/MacOS/OpenEmuLibretroBridge")
        return FileManager.default.fileExists(atPath: exe.path) ? exe : nil
    }

    private func findTemplateBinary() -> URL? {
        let coresDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/OpenEmu/Cores")
        guard let plugins = try? FileManager.default.contentsOfDirectory(
            at: coresDir, includingPropertiesForKeys: nil
        ) else { return nil }

        for plugin in plugins where plugin.pathExtension == "oecoreplugin" {
            let macOS = plugin.appendingPathComponent("Contents/MacOS")
            if let bins = try? FileManager.default.contentsOfDirectory(
                at: macOS, includingPropertiesForKeys: nil
            ), let bin = bins.first {
                return bin
            }
        }
        return nil
    }
}

// MARK: - PreferencePane

extension PrefCoresController: PreferencePane {
    var icon: NSImage? { NSImage(named: "cores_tab_icon") }
    var panelTitle: String { "Cores" }
    var viewSize: NSSize { NSSize(width: 640, height: 480) }
}
