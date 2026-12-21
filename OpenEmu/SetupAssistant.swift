// Copyright (c) 2021, OpenEmu Team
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
import Finite

final class SetupAssistant: NSViewController {
    
    private enum State: Int {
        case videoIntro, welcome, coreSelection, lastScreen, end
    }
    
    static let hasFinishedKey = "setupAssistantFinished"

    @IBOutlet private var replaceView: NSView!
    @IBOutlet private var coreListDownloadView: NSView!
    @IBOutlet private var coreListDownloadProgress: NSProgressIndicator!
    @IBOutlet private var welcomeView: NSView!
    @IBOutlet private var coreSelectionView: NSView!
    @IBOutlet private var lastStepView: NSView!
    @IBOutlet private var installCoreTableView: NSTableView!
    @IBOutlet private var backButton: NSButton!
    @IBOutlet private var nextButton: NSButton!
    
    var completionBlock: (() -> Void)?
    var showsWhatsNewOnly: Bool

    init(showsWhatsNewOnly: Bool = false) {
        self.showsWhatsNewOnly = showsWhatsNewOnly
        super.init(nibName: "SetupAssistant", bundle: nil)
    }

    required init?(coder: NSCoder) {
        self.showsWhatsNewOnly = false
        super.init(coder: coder)
    }
    
    /// installCoreTableView data source
    private var coresToDownload = [SetupCoreInfo]()
    private let viewTransition: CATransition = {
        let viewTransition = CATransition()
        viewTransition.type = .fade
        viewTransition.subtype = .fromRight
        viewTransition.timingFunction = CAMediaTimingFunction(name: .default)
        viewTransition.duration = 1
        return viewTransition
    }()
    private var fsm = StateMachine<State>(initial: .videoIntro) { c in
        c.allow(from: .videoIntro, to: .welcome)
        c.allow(from: .welcome, to: [.videoIntro, .coreSelection])
        c.allow(from: .coreSelection, to: [.welcome, .lastScreen])
        c.allow(from: .lastScreen, to: [.coreSelection, .end])
        c.allow(from: .end, to: .lastScreen)
    }
    
    override func viewDidLoad() {
        super.viewDidLoad()

        installFullReleaseNotes()
        
        if showsWhatsNewOnly {
            backButton.isHidden = true
            nextButton.isHidden = true
            switchToView(lastStepView, transitionType: .fade)
        } else {
            attemptInitialCoreListUpdate()
        }
        
        replaceView.wantsLayer = true
        replaceView.animations = ["subviews" : viewTransition]
        
        setUpFiniteStateMachine()
    }

    private func installFullReleaseNotes() {
        let notes = """
        OpenEmuARM 2.3.0 adds two systems, a controller-first Big Picture mode, wider disc-image support, and more RetroAchievements. The app also includes the PokeMini core for offline use.

        NINTENDO 3DS
        • Added the native Azahar core with five screen layouts, 1x to 6x internal resolution, bottom-screen touch input, save states, and in-game saves.
        • The first launch of a 3DS game can take up to a minute while graphics are prepared. OpenEmuARM shows a “Getting your game ready” card during that work.
        • Stereo 3D, camera, and microphone support are not available yet.
        Thanks @Kinestrata for the 3DS system plugin and audio, graphics, and stability work (#830, #867, #865).

        PLAYSTATION 2
        • Added the experimental native PS2 core based on ARMSX2/PCSX2. Players must provide their own PS2 BIOS.
        • RetroAchievements run in softcore mode. Controller rumble can be enabled in Preferences > Gameplay.
        Thanks @leocck for PS2 RetroAchievements (#855).

        BIG PICTURE AND ARTWORK
        • Added Big Picture, a full-screen interface for browsing and starting games with a controller. Open it from Window > Big Picture or press Control-Command-B. Start + Select (Options + Create on PlayStation controllers) returns to the library.
        • Artwork is stored in a durable library. Import artwork from a game’s right-click menu, use Import Artwork from Folder, and configure SteamGridDB and ScreenScraper in Preferences > Artwork. Artwork can also be included in the backup folder.

        DISC FORMATS AND RETROACHIEVEMENTS
        • Added CHD support for nine disc systems, CSO and ZSO support for PS2, WIA and GCZ support for GameCube and Wii, and multi-disc .m3u playlists for Dreamcast. RetroAchievements recognize these formats like the original dumps.
        • Added achievements and cheats for PS2, Dreamcast, GameCube, Wii, Intellivision, Atari Jaguar, ColecoVision, and FinalBurn Neo arcade. These systems use softcore mode for achievements. On-screen trackers can be hidden in softcore mode.
        Thanks @leocck for CHD and disc-format work (#859, #778), and for the expanded RetroAchievements support (#768, #855).

        ARCADE AND OTHER ADDITIONS
        • Added FinalBurn Neo as an Arcade core and updated MAME to 0.289. MAME remains the default. FinalBurn Neo can find a disk image beside its game ZIP, as with Killer Instinct.
        • Added a default volume slider in Preferences > Gameplay.
        • Added Wiimote Upright or Sideways orientation in Controls preferences, plus 1x to 6x internal resolution for GameCube and Wii.
        • Controllers keep their assigned player slots. When a controller disconnects, the remaining automatic assignments move down after the game closes; manually assigned players stay in place. Unrecognized controllers are ignored in Controls.
        • Added optional Archipelago client connections to a running game. This is off by default.
        • Cloud Sync now keeps older saves in .versions, asks which save to keep after changes on two Macs, and backs up save states, PSP and Wii save folders, and Mednafen memory cards per game.
        • Bundled the PokeMini core and system plugin so Pokémon mini games can be used without a separate core download.
        Thanks @leocck for FinalBurn Neo and MAME work (#774, #807, #809, #856); @Kinestrata for Wiimote orientation and GameCube/Wii resolution (#870); @skhaz for controller assignment behavior (#792); and @RusselProuse34 for Archipelago support (#827).

        BUG FIXES
        • Full-screen windows now stay below the camera notch on MacBooks, and Nintendo DS no longer clips there. Thanks @LISMSDXMT (#762).
        • Fixed audio hangs and crackling when the Mac output device runs at 44.1 kHz. Closing a game now stops audio fully. Thanks @GravityUnown (#853).
        • Fixed audio stuttering caused by display waits. Thanks @PSiAU (#777).
        • PS2 now resumes autosaves without a black screen, ignores PlayStation BIOS files and unrelated .bin files when selecting a PS2 BIOS, reports load errors, closes its game window if the engine stalls, and supports player 2. Thanks @CamberwelK (#866).
        • Fixed Dolphin hanging when its internal resolution changes.
        • Fixed a crash when customizing the toolbar. Thanks @Kinestrata (#884).
        • Fixed crashes when importing several PlayStation discs at once and freezes while requesting cover art. Thanks @KriTaeCotus (#776).
        • Fixed decoding of PlayStation GameShark cheats. Thanks @leocck (#811).
        • Fixed DualShock 4 Bluetooth on macOS 27 and DualSense Bluetooth input decoding. Thanks @skhaz (#767), @BigBossWHD (#735), and @iSkippy (#730).
        • OpenEmuARM now backs up changed saves before quitting. Thanks @skhaz (#766, #765).
        • The “Still Syncing” prompt now stops repeating after three wait attempts.
        """

        func findBackgroundView(in view: NSView) -> BackgroundImageView? {
            if let backgroundView = view as? BackgroundImageView {
                return backgroundView
            }
            for subview in view.subviews {
                if let backgroundView = findBackgroundView(in: subview) {
                    return backgroundView
                }
            }
            return nil
        }

        guard let lastStepView,
              let backgroundView = findBackgroundView(in: lastStepView),
              let titleField = backgroundView.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue.hasPrefix("What’s New") }),
              let oldNotesField = backgroundView.subviews.compactMap({ $0 as? NSTextField }).first(where: { $0.stringValue == "OpenEmuARM 2.3.0" }) else { return }

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = .labelColor
        textView.font = .systemFont(ofSize: 12)
        textView.string = notes
        textView.textContainerInset = NSSize(width: 0, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.frame = NSRect(x: 0, y: 0, width: 400, height: 1_800)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        scrollView.documentView = textView
        let parentConstraints = backgroundView.constraints.filter {
            ($0.firstItem as? NSView) === oldNotesField || ($0.secondItem as? NSView) === oldNotesField
        }
        NSLayoutConstraint.deactivate(parentConstraints)
        oldNotesField.removeFromSuperview()
        backgroundView.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor, constant: 19),
            scrollView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor, constant: -36),
            scrollView.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 8),
            scrollView.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor, constant: -52)
        ])
    }
    
    override func viewDidAppear() {
        super.viewDidAppear()

        guard showsWhatsNewOnly, let window = view.window else { return }
        window.setContentSize(NSSize(width: 560, height: 380))
        window.center()
    }

    @IBAction private func backEvent(_ sender: Any?) {
        if let state = State(rawValue: fsm.state.rawValue-1) {
            try? fsm.transition(to: state)
        }
    }
    
    @IBAction private func nextEvent(_ sender: Any?) {
        if let state = State(rawValue: fsm.state.rawValue+1) {
            try? fsm.transition(to: state)
        }
    }
    
    private func setUpFiniteStateMachine() {
        
        // Video introduction
        
        fsm.onTransitions(from: .videoIntro, to: .welcome) { [unowned self] in
            dissolveToView(welcomeView)
        }
        
        // Welcome screen
        
        fsm.onTransitions(from: .videoIntro, to: .welcome) { [unowned self] in
            // Note: we are not worrying about a core being removed from the core list
            let knownCores = coresToDownload.compactMap(\.core)
            for core in CoreUpdater.shared.coreList {
                if !knownCores.contains(core) {
                    coresToDownload.append(SetupCoreInfo(core: core))
                }
            }
            // Check if a core is set as default in AppDelegate
            for coreInfo in coresToDownload {
                let coreID = coreInfo.core.bundleIdentifier
                let systemIDs = coreInfo.core.systemIdentifiers
                
                for systemID in systemIDs {
                    let key = "defaultCore.\(systemID)"
                    if let defaultCoreID = UserDefaults.standard.string(forKey: key),
                       defaultCoreID.caseInsensitiveCompare(coreID) == .orderedSame {
                        coreInfo.isDefaultCore = true
                    }
                }
            }
        }
        fsm.onTransitions(from: .welcome, to: .coreSelection) { [unowned self] in
            goForwardToView(coreSelectionView)
        }
        
        // Core selection screen
        
        fsm.onTransitions(from: .coreSelection, to: .lastScreen) { [unowned self] in
            // Note: if the user selected a few cores and clicked next, we start downloading them.
            //       if the user goes back to the core selection screen, they shouldn't really deselect because
            //       once the download started, we don't cancel or remove it
            for coreInfo in coresToDownload {
                guard coreInfo.isSelected && !coreInfo.isDownloadRequested else { continue }
                guard coreInfo.core.appcastItem != nil else { continue }
                coreInfo.core.start()
                coreInfo.isDownloadRequested = true
            }
        }
        fsm.onTransitions(from: .coreSelection, to: .welcome) { [unowned self] in
            goBackToView(welcomeView)
        }
        fsm.onTransitions(from: .coreSelection, to: .lastScreen) { [unowned self] in
            goForwardToView(lastStepView)
        }
        
        // Last screen
        
        fsm.onTransitions(from: .lastScreen, to: .coreSelection) { [unowned self] in
            goBackToView(coreSelectionView)
        }
        
        // This is the end, beautiful friend
        
        fsm.onTransitions(from: .lastScreen, to: .end) { [unowned self] in
            // Mark setup done
            UserDefaults.standard.set(true, forKey: Self.hasFinishedKey)
            
            if let completionBlock = completionBlock {
                completionBlock()
            }
        }
    }
    
    private func attemptInitialCoreListUpdate() {
        coreListDownloadProgress.startAnimation(nil)
        CoreUpdater.shared.checkForNewCores { error in
            self.initialCoreListUpdateDidComplete(error: error)
        }
    }
    
    private func initialCoreListUpdateDidComplete(error: Error?) {
        coreListDownloadProgress.stopAnimation(nil)

        if error == nil {
            coreListDownloadView.isHidden = true
            nextEvent(nil)
            return
        }
        
        let alert = OEAlert()
        alert.messageText = NSLocalizedString("OpenEmu could not download required data from the internet", comment: "Setup Assistant")
        alert.informativeText = String(format: NSLocalizedString("An error occurred while preparing the setup assistant. (%@) Make sure you are connected to the internet and try again.", comment: "Setup Assistant"), error!.localizedDescription)
        alert.defaultButtonTitle = NSLocalizedString("Retry", comment: "")
        alert.alternateButtonTitle = NSLocalizedString("Quit OpenEmu", comment: "")
        alert.beginSheetModal(for: view.window!) { result in
            if result == .alertSecondButtonReturn {
                NSApp.terminate(nil)
            }
            self.attemptInitialCoreListUpdate()
        }
    }
    
    // MARK: - View switching
    
    private func goBackToView(_ view: NSView) {
        switchToView(view, transitionType: .push, transitionSubtype: .fromLeft)
    }
    
    private func goForwardToView(_ view: NSView) {
        switchToView(view, transitionType: .push, transitionSubtype: .fromRight)
    }
    
    private func dissolveToView(_ view: NSView) {
        switchToView(view, transitionType: .fade)
    }
    
    private func switchToView(_ view: NSView, transitionType: CATransitionType, transitionSubtype: CATransitionSubtype? = nil) {
        viewTransition.type = transitionType
        viewTransition.subtype = transitionSubtype
        
        view.frame = replaceView.frame
        
        if replaceView.subviews.isEmpty {
            replaceView.animator().addSubview(view)
        } else if let oldView = replaceView.subviews.first {
            replaceView.animator().replaceSubview(oldView, with: view)
        }
    }
}

extension SetupAssistant: NSTableViewDataSource {
    
    func numberOfRows(in tableView: NSTableView) -> Int {
        return coresToDownload.count
    }
    
    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        guard let identifier = tableColumn?.identifier else { return nil }
        let coreInfo = coresToDownload[row]
        
        switch identifier {
        case .checkbox:
            return coreInfo.isSelected
        case .coreName:
            return coreInfo.core.name
        case .coreSystem:
            return coreInfo.core.systemNames.joined(separator: ", ")
        default:
            return nil
        }
    }
    
    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
        if tableColumn?.identifier == .checkbox {
            let coreInfo = coresToDownload[row]
            coreInfo.isSelected = object as? Bool ?? false
        }
    }
}

extension SetupAssistant: NSTableViewDelegate {
    
    func tableView(_ tableView: NSTableView, shouldEdit tableColumn: NSTableColumn?, row: Int) -> Bool {
        if tableColumn?.identifier == .checkbox {
            let coreInfo = coresToDownload[row]
            return !coreInfo.isDownloadRequested
        }
        return false
    }
    
    func tableView(_ tableView: NSTableView, dataCellFor tableColumn: NSTableColumn?, row: Int) -> NSCell? {
        let cell = tableColumn?.dataCell(forRow: row) as? NSCell
        
        if tableColumn?.identifier == .checkbox {
            let coreInfo = coresToDownload[row]
            let buttonCell = cell as? NSButtonCell
            buttonCell?.isEnabled = !coreInfo.isDownloadRequested
            
            if coreInfo.isDefaultCore {
                buttonCell?.isEnabled = false
            }
        }
        return cell
    }
}

private extension NSUserInterfaceItemIdentifier {
    static let checkbox   = NSUserInterfaceItemIdentifier("enabled")
    static let coreName   = NSUserInterfaceItemIdentifier("emulatorName")
    static let coreSystem = NSUserInterfaceItemIdentifier("emulatorSystem")
}

private class SetupCoreInfo {
    weak var core: CoreDownload!
    var isSelected = true
    var isDownloadRequested = false
    var isDefaultCore = false
    
    init(core: CoreDownload) {
        self.core = core
    }
}
