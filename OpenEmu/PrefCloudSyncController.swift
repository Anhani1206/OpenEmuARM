// Copyright (c) 2024, OpenEmu Team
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

/// Preferences pane that lets users connect/disconnect their Google Drive account
/// for the Save Sync feature and see the current connection status.
final class PrefCloudSyncController: NSViewController {
    
    // MARK: - Google Drive UI (retained for future re-enablement)

    private let headerLabel       = NSTextField(labelWithString: "")
    private let descLabel         = NSTextField(wrappingLabelWithString: "")
    private let signInButton      = NSButton()
    private let signOutButton     = NSButton()
    private let divider           = NSBox()
    private let statusDot         = NSTextField(labelWithString: "●")
    private let statusLabel       = NSTextField(labelWithString: "")
    private let syncNowButton     = NSButton()
    private let syncInfoLabel     = NSTextField(wrappingLabelWithString: "")
    private let loadingIndicator  = NSProgressIndicator()
    private let scrollView        = NSScrollView()
    private let tableView         = NSTableView()
    private let lastSyncedLabel   = NSTextField(labelWithString: "")
    private var cloudFiles: [OESaveSyncManager.DriveFile] = []

    // MARK: - Backup Folder UI

    private let bkHeaderLabel     = NSTextField(labelWithString: "")
    private let bkDescLabel       = NSTextField(wrappingLabelWithString: "")
    private let bkStatusDot       = NSTextField(labelWithString: "●")
    private let bkStatusLabel     = NSTextField(labelWithString: "")
    private let bkFolderPathLabel = NSTextField(labelWithString: "")
    private let bkChooseButton    = NSButton()
    private let bkOpenFinderButton = NSButton()
    private let bkRemoveButton    = NSButton()
    private let bkLastSyncedLabel = NSTextField(labelWithString: "")
    private let bkNoteLabel       = NSTextField(wrappingLabelWithString: "")
    private let artworkHeaderLabel = NSTextField(labelWithString: "Artwork Backup")
    private let artworkScopePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let restoreArtworkButton = NSButton()
    private let artworkBackupStatusLabel = NSTextField(wrappingLabelWithString: "")
    private var bkStatusToken: NSObjectProtocol?
    
    private lazy var dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .short
        return df
    }()
    
    private lazy var tableDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .short
        df.timeStyle = .short
        return df
    }()
    
    // MARK: - Notification Token
    
    private var syncStatusToken: NSObjectProtocol?
    
    // MARK: - Lifecycle
    
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 468, height: 430))
        buildUI()
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()
        updateBackupStatus()

        bkStatusToken = NotificationCenter.default.addObserver(
            forName: .OEFolderBackupStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateBackupStatus()
        }
    }
    
    deinit {
        if let token = syncStatusToken  { NotificationCenter.default.removeObserver(token) }
        if let token = bkStatusToken    { NotificationCenter.default.removeObserver(token) }
    }
    
    // MARK: - TableView Setup
    
    private func setupTableView() {
        tableView.delegate = self
        tableView.dataSource = self
        tableView.headerView = NSTableHeaderView()
        tableView.rowHeight = 20
        tableView.gridStyleMask = .solidHorizontalGridLineMask
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        
        let sysCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("System"))
        sysCol.headerCell.stringValue = "System"
        sysCol.width = 60
        tableView.addTableColumn(sysCol)
        
        let fileCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Filename"))
        fileCol.headerCell.stringValue = "Filename"
        fileCol.width = 200
        tableView.addTableColumn(fileCol)
        
        let dateCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Modified"))
        dateCol.headerCell.stringValue = "Modified"
        dateCol.width = 120
        tableView.addTableColumn(dateCol)
        
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder
    }
    
    // MARK: - Build UI
    
    private func buildUI() {
        // ── Header ──────────────────────────────────────────────────
        bkHeaderLabel.stringValue = "Backup Folder"
        bkHeaderLabel.font = .boldSystemFont(ofSize: 15)
        bkHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkHeaderLabel)

        // ── Description ─────────────────────────────────────────────
        bkDescLabel.stringValue = "Automatically back up save states, battery saves, and BIOS files to any folder. Choose a folder inside iCloud Drive to sync across your Macs, or use Dropbox, an external drive, or any local path."
        bkDescLabel.font = .systemFont(ofSize: 12)
        bkDescLabel.textColor = .secondaryLabelColor
        bkDescLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkDescLabel)

        // ── Status row ───────────────────────────────────────────────
        bkStatusDot.font = .systemFont(ofSize: 14)
        bkStatusDot.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkStatusDot)

        bkStatusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        bkStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkStatusLabel)

        // ── Folder path ──────────────────────────────────────────────
        bkFolderPathLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        bkFolderPathLabel.textColor = .secondaryLabelColor
        bkFolderPathLabel.lineBreakMode = .byTruncatingMiddle
        bkFolderPathLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkFolderPathLabel)

        // ── Buttons ──────────────────────────────────────────────────
        bkChooseButton.title = "Choose Folder…"
        bkChooseButton.bezelStyle = .rounded
        bkChooseButton.controlSize = .regular
        bkChooseButton.font = .systemFont(ofSize: 13)
        bkChooseButton.target = self
        bkChooseButton.action = #selector(chooseBackupFolder)
        bkChooseButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkChooseButton)

        bkOpenFinderButton.title = "Show in Finder"
        bkOpenFinderButton.bezelStyle = .rounded
        bkOpenFinderButton.controlSize = .regular
        bkOpenFinderButton.font = .systemFont(ofSize: 13)
        bkOpenFinderButton.target = self
        bkOpenFinderButton.action = #selector(openBackupInFinder)
        bkOpenFinderButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkOpenFinderButton)

        bkRemoveButton.title = "Remove"
        bkRemoveButton.bezelStyle = .rounded
        bkRemoveButton.controlSize = .regular
        bkRemoveButton.font = .systemFont(ofSize: 13)
        bkRemoveButton.target = self
        bkRemoveButton.action = #selector(removeBackupFolder)
        bkRemoveButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkRemoveButton)

        // ── Last synced ──────────────────────────────────────────────
        bkLastSyncedLabel.font = .systemFont(ofSize: 11)
        bkLastSyncedLabel.textColor = .secondaryLabelColor
        bkLastSyncedLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkLastSyncedLabel)

        // ── Note ─────────────────────────────────────────────────────
        bkNoteLabel.stringValue = "ROMs are not included in the backup."
        bkNoteLabel.font = .systemFont(ofSize: 11)
        bkNoteLabel.textColor = .tertiaryLabelColor
        bkNoteLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bkNoteLabel)

        artworkHeaderLabel.font = .boldSystemFont(ofSize: 15)
        artworkHeaderLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(artworkHeaderLabel)

        artworkScopePopup.addItems(withTitles: ["Don't back up artwork", "Pinned picks and history", "All artwork"])
        artworkScopePopup.item(at: 0)?.tag = OEArtworkBackup.Scope.off.rawValue
        artworkScopePopup.item(at: 1)?.tag = OEArtworkBackup.Scope.pinnedAndHistory.rawValue
        artworkScopePopup.item(at: 2)?.tag = OEArtworkBackup.Scope.everything.rawValue
        artworkScopePopup.selectItem(withTag: OEArtworkBackup.configuredScope.rawValue)
        artworkScopePopup.target = self
        artworkScopePopup.action = #selector(artworkScopeChanged)
        artworkScopePopup.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(artworkScopePopup)

        restoreArtworkButton.title = "Restore Artwork from Backup"
        restoreArtworkButton.bezelStyle = .rounded
        restoreArtworkButton.target = self
        restoreArtworkButton.action = #selector(restoreArtwork)
        restoreArtworkButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(restoreArtworkButton)

        artworkBackupStatusLabel.stringValue = "Artwork backup only adds files. Restore never replaces a picture; conflicting copies are kept side by side."
        artworkBackupStatusLabel.font = .systemFont(ofSize: 11)
        artworkBackupStatusLabel.textColor = .secondaryLabelColor
        artworkBackupStatusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(artworkBackupStatusLabel)

        // ── Layout ───────────────────────────────────────────────────
        NSLayoutConstraint.activate([
            bkHeaderLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 24),
            bkHeaderLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            bkHeaderLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),

            bkDescLabel.topAnchor.constraint(equalTo: bkHeaderLabel.bottomAnchor, constant: 8),
            bkDescLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            bkDescLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),

            bkStatusDot.topAnchor.constraint(equalTo: bkDescLabel.bottomAnchor, constant: 18),
            bkStatusDot.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),

            bkStatusLabel.centerYAnchor.constraint(equalTo: bkStatusDot.centerYAnchor),
            bkStatusLabel.leadingAnchor.constraint(equalTo: bkStatusDot.trailingAnchor, constant: 6),

            bkFolderPathLabel.topAnchor.constraint(equalTo: bkStatusDot.bottomAnchor, constant: 10),
            bkFolderPathLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            bkFolderPathLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),

            bkChooseButton.topAnchor.constraint(equalTo: bkFolderPathLabel.bottomAnchor, constant: 14),
            bkChooseButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 34),

            bkOpenFinderButton.centerYAnchor.constraint(equalTo: bkChooseButton.centerYAnchor),
            bkOpenFinderButton.leadingAnchor.constraint(equalTo: bkChooseButton.trailingAnchor, constant: 8),

            bkRemoveButton.centerYAnchor.constraint(equalTo: bkChooseButton.centerYAnchor),
            bkRemoveButton.leadingAnchor.constraint(equalTo: bkOpenFinderButton.trailingAnchor, constant: 8),

            bkLastSyncedLabel.topAnchor.constraint(equalTo: bkChooseButton.bottomAnchor, constant: 12),
            bkLastSyncedLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            bkLastSyncedLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),

            bkNoteLabel.topAnchor.constraint(equalTo: bkLastSyncedLabel.bottomAnchor, constant: 8),
            bkNoteLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            bkNoteLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),

            artworkHeaderLabel.topAnchor.constraint(equalTo: bkNoteLabel.bottomAnchor, constant: 22),
            artworkHeaderLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            artworkHeaderLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),
            artworkScopePopup.topAnchor.constraint(equalTo: artworkHeaderLabel.bottomAnchor, constant: 10),
            artworkScopePopup.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 34),
            restoreArtworkButton.centerYAnchor.constraint(equalTo: artworkScopePopup.centerYAnchor),
            restoreArtworkButton.leadingAnchor.constraint(equalTo: artworkScopePopup.trailingAnchor, constant: 8),
            artworkBackupStatusLabel.topAnchor.constraint(equalTo: artworkScopePopup.bottomAnchor, constant: 10),
            artworkBackupStatusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 36),
            artworkBackupStatusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -36),
            artworkBackupStatusLabel.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -20),
        ])
    }
    
    // MARK: - Status Update
    
    private func updateStatus() {
        let isSignedIn = OESaveSyncManager.shared.isSignedIn
        
        if isSignedIn {
            statusDot.textColor    = NSColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1)  // green
            statusLabel.stringValue = "Connected"
            statusLabel.textColor   = NSColor(red: 0.2, green: 0.78, blue: 0.35, alpha: 1)
            fetchCloudFiles()
        } else {
            statusDot.textColor    = NSColor(red: 0.87, green: 0.20, blue: 0.18, alpha: 1) // red
            statusLabel.stringValue = "Not Connected"
            statusLabel.textColor   = NSColor(red: 0.87, green: 0.20, blue: 0.18, alpha: 1)
            cloudFiles = []
            tableView.reloadData()
        }
        
        signInButton.isHidden  = isSignedIn
        signOutButton.isHidden = !isSignedIn
        
        scrollView.isHidden    = !isSignedIn
        syncNowButton.isHidden = !isSignedIn
        lastSyncedLabel.isHidden = !isSignedIn
        
        if isSignedIn {
            if let date = OESaveSyncManager.shared.lastSyncDate {
                lastSyncedLabel.stringValue = "Last synced: \(dateFormatter.string(from: date))"
            } else {
                lastSyncedLabel.stringValue = "Not synced yet"
            }
        }
    }
    
    private func fetchCloudFiles() {
        guard OESaveSyncManager.shared.isSignedIn else { return }
        
        loadingIndicator.startAnimation(nil)
        
        Task {
            do {
                let files = try await OESaveSyncManager.shared.fetchCloudFileList()
                await MainActor.run {
                    self.cloudFiles = files.sorted { ($0.modifiedTime ?? .distantPast) > ($1.modifiedTime ?? .distantPast) }
                    self.tableView.reloadData()
                    self.loadingIndicator.stopAnimation(nil)
                }
            } catch {
                await MainActor.run {
                    self.loadingIndicator.stopAnimation(nil)
                }
            }
        }
    }
    
    private func updateBackupStatus() {
        let mgr    = OEFolderBackupManager.shared
        let green  = NSColor(red: 0.2,  green: 0.78, blue: 0.35, alpha: 1)
        let red    = NSColor(red: 0.87, green: 0.20, blue: 0.18, alpha: 1)
        let yellow = NSColor(red: 0.95, green: 0.73, blue: 0.00, alpha: 1)
        let gray   = NSColor.secondaryLabelColor

        let hasFolderURL = mgr.backupFolderURL != nil

        switch mgr.status {
        case .noFolderSelected:
            bkStatusDot.textColor     = gray
            bkStatusLabel.stringValue = "No folder selected"
            bkStatusLabel.textColor   = gray
        case .idle:
            bkStatusDot.textColor     = green
            bkStatusLabel.stringValue = "Active"
            bkStatusLabel.textColor   = green
        case .syncing:
            bkStatusDot.textColor     = yellow
            bkStatusLabel.stringValue = "Syncing…"
            bkStatusLabel.textColor   = yellow
        case .failed:
            bkStatusDot.textColor     = red
            bkStatusLabel.stringValue = "Last backup failed"
            bkStatusLabel.textColor   = red
        @unknown default:
            break
        }

        bkFolderPathLabel.stringValue  = mgr.backupFolderURL?.path ?? ""
        bkOpenFinderButton.isHidden    = !hasFolderURL
        bkRemoveButton.isHidden        = !hasFolderURL

        if let date = mgr.lastBackupDate {
            bkLastSyncedLabel.stringValue = "Last backed up: \(dateFormatter.string(from: date))"
        } else if hasFolderURL {
            bkLastSyncedLabel.stringValue = "No backup yet"
        } else {
            bkLastSyncedLabel.stringValue = ""
        }
    }

    @objc private func artworkScopeChanged() {
        OEArtworkBackup.configuredScope = OEArtworkBackup.Scope(rawValue: artworkScopePopup.selectedTag()) ?? .pinnedAndHistory
        if let result = OEFolderBackupManager.shared.backUpArtwork() {
            switch result {
            case .success(let report):
                artworkBackupStatusLabel.stringValue = "Backed up \(report.copied) picture(s); \(report.keptBoth) conflicting copy/copies were kept alongside the existing files."
            case .failure(.overlapping):
                artworkBackupStatusLabel.stringValue = "The artwork and backup folders overlap. Choose a separate backup folder."
            case .failure:
                artworkBackupStatusLabel.stringValue = "Artwork backup could not finish. Existing files were left in place."
            }
        } else {
            artworkBackupStatusLabel.stringValue = "Choose a backup folder above to back up artwork."
        }
    }

    @objc private func restoreArtwork() {
        restoreArtworkButton.isEnabled = false
        artworkBackupStatusLabel.stringValue = "Restoring artwork…"
        OEFolderBackupManager.shared.restoreArtwork { [weak self] result in
            guard let self = self else { return }
            self.restoreArtworkButton.isEnabled = true
            switch result {
            case .success(let report):
                self.artworkBackupStatusLabel.stringValue = "Restored \(report.copied) picture(s); \(report.keptBoth) conflicting copies were kept alongside yours. Nothing was replaced."
                Task { @MainActor in OEBigPictureArt.shared.reset() }
            case .failure(.nothingToRestore):
                self.artworkBackupStatusLabel.stringValue = "There is no artwork in the backup folder yet."
            case .failure(.overlapping):
                self.artworkBackupStatusLabel.stringValue = "The artwork and backup folders overlap, so there is nothing to copy."
            case .failure:
                self.artworkBackupStatusLabel.stringValue = "Restore stopped before finishing. Nothing was replaced; run it again to continue."
            }
        }
    }

    @objc private func chooseBackupFolder() {
        guard let window = view.window else { return }
        OEFolderBackupManager.shared.chooseFolder(relativeTo: window) { [weak self] _ in
            self?.updateBackupStatus()
        }
    }

    @objc private func openBackupInFinder() {
        guard let url = OEFolderBackupManager.shared.backupFolderURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func removeBackupFolder() {
        OEFolderBackupManager.shared.removeFolder()
        updateBackupStatus()
    }

    // MARK: - Actions

    @objc private func signIn() {
        OESaveSyncManager.shared.signIn()
    }
    
    @objc private func signOut() {
        let alert = NSAlert()
        alert.messageText     = "Sign Out of Google Drive?"
        alert.informativeText = "Your local saves will not be affected. You can sign back in at any time."
        alert.addButton(withTitle: "Sign Out")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        OESaveSyncManager.shared.signOut()
        updateStatus()
    }
    
    @objc private func syncNow() {
        OESaveSyncManager.shared.performFullSyncCheck()
        fetchCloudFiles()
    }
}

// MARK: - TableView Data Source & Delegate

extension PrefCloudSyncController: NSTableViewDataSource, NSTableViewDelegate {
    
    func numberOfRows(in tableView: NSTableView) -> Int {
        return cloudFiles.count
    }
    
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("CloudFileCell")
        var view = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField
        
        if view == nil {
            view = NSTextField(labelWithString: "")
            view?.identifier = identifier
            view?.font = .systemFont(ofSize: 11)
        }
        
        let file = cloudFiles[row]
        let name = file.name ?? "Unknown"
        
        switch tableColumn?.identifier.rawValue {
        case "System":
            // Attempt to extract system from path: "openemu.system.gba/Game.sav"
            let parts = name.components(separatedBy: CharacterSet(charactersIn: "/\\"))
            if let firstPart = parts.first {
                let sys = String(firstPart).replacingOccurrences(of: "openemu.system.", with: "").uppercased()
                view?.stringValue = sys
            } else {
                view?.stringValue = "???"
            }
            
        case "Filename":
            let parts = name.components(separatedBy: CharacterSet(charactersIn: "/\\"))
            if let lastPart = parts.last {
                view?.stringValue = String(lastPart)
            } else {
                view?.stringValue = name
            }
            
        case "Modified":
            if let date = file.modifiedTime {
                view?.stringValue = tableDateFormatter.string(from: date)
            } else {
                view?.stringValue = "-"
            }
            
        default:
            break
        }
        
        return view
    }
}

// MARK: - PreferencePane

extension PrefCloudSyncController: PreferencePane {
    
    var icon: NSImage? {
        // Use the built-in iCloud/cloud SF Symbol (available macOS 11+), fallback to nil.
        if #available(macOS 11.0, *) {
            return NSImage(systemSymbolName: "icloud.and.arrow.up", accessibilityDescription: "Cloud Sync")
        }
        return NSImage(named: NSImage.networkName)
    }
    
    var panelTitle: String { "Cloud Sync" }
    
    var viewSize: NSSize { NSSize(width: 468, height: 320) }
}
