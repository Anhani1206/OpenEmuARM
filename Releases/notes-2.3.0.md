## What's New in 2.3.0

OpenEmuARM 2.3.0 adds two systems, a controller-first Big Picture mode, wider disc-image support, and more RetroAchievements. The app also includes the PokeMini core for offline use.

### Nintendo 3DS

- Added the native Azahar core with five screen layouts, 1x to 6x internal resolution, bottom-screen touch input, save states, and in-game saves.
- The first launch of a 3DS game can take up to a minute while graphics are prepared. OpenEmuARM shows a “Getting your game ready” card during that work.
- Stereo 3D, camera, and microphone support are not available yet.

Thanks @Kinestrata for the 3DS system plugin and audio, graphics, and stability work (#830, #867, #865).

### PlayStation 2

- Added the experimental native PS2 core based on ARMSX2/PCSX2. Players must provide their own PS2 BIOS.
- RetroAchievements run in softcore mode. Controller rumble can be enabled in Preferences > Gameplay.

Thanks @leocck for PS2 RetroAchievements (#855).

### Big Picture and artwork

- Added Big Picture, a full-screen interface for browsing and starting games with a controller. Open it from Window > Big Picture or press Control-Command-B. Start + Select (Options + Create on PlayStation controllers) returns to the library.
- Artwork is stored in a durable library. Import artwork from a game’s right-click menu, use Import Artwork from Folder, and configure SteamGridDB and ScreenScraper in Preferences > Artwork. Artwork can also be included in the backup folder.

### Disc formats and RetroAchievements

- Added CHD support for nine disc systems, CSO and ZSO support for PS2, WIA and GCZ support for GameCube and Wii, and multi-disc `.m3u` playlists for Dreamcast. RetroAchievements recognize these formats like the original dumps.
- Added achievements and cheats for PS2, Dreamcast, GameCube, Wii, Intellivision, Atari Jaguar, ColecoVision, and FinalBurn Neo arcade. These systems use softcore mode for achievements. On-screen trackers can be hidden in softcore mode.

Thanks @leocck for CHD and disc-format work (#859, #778), and for the expanded RetroAchievements support (#768, #855).

### Arcade and other additions

- Added FinalBurn Neo as an Arcade core and updated MAME to 0.289. MAME remains the default. FinalBurn Neo can find a disk image beside its game ZIP, as with Killer Instinct.
- Added a default volume slider in Preferences > Gameplay.
- Added Wiimote Upright or Sideways orientation in Controls preferences, plus 1x to 6x internal resolution for GameCube and Wii.
- Controllers keep their assigned player slots. When a controller disconnects, the remaining automatic assignments move down after the game closes; manually assigned players stay in place. Unrecognized controllers are ignored in Controls.
- Added optional Archipelago client connections to a running game. This is off by default.
- Cloud Sync now keeps older saves in `.versions`, asks which save to keep after changes on two Macs, and backs up save states, PSP and Wii save folders, and Mednafen memory cards per game.
- Bundled the PokeMini core and system plugin so Pokémon mini games can be used without a separate core download.

Thanks @leocck for FinalBurn Neo and MAME work (#774, #807, #809, #856); @Kinestrata for Wiimote orientation and GameCube/Wii resolution (#870); @skhaz for controller assignment behavior (#792); and @RusselProuse34 for Archipelago support (#827).

## Bug Fixes

- Full-screen windows now stay below the camera notch on MacBooks, and Nintendo DS no longer clips there. Thanks @LISMSDXMT (#762).
- Fixed audio hangs and crackling when the Mac output device runs at 44.1 kHz. Closing a game now stops audio fully. Thanks @GravityUnown (#853).
- Fixed audio stuttering caused by display waits. Thanks @PSiAU (#777).
- PS2 now resumes autosaves without a black screen, ignores PlayStation BIOS files and unrelated `.bin` files when selecting a PS2 BIOS, reports load errors, closes its game window if the engine stalls, and supports player 2. Thanks @CamberwelK (#866).
- Fixed Dolphin hanging when its internal resolution changes.
- Fixed a crash when customizing the toolbar. Thanks @Kinestrata (#884).
- Fixed crashes when importing several PlayStation discs at once and freezes while requesting cover art. Thanks @KriTaeCotus (#776).
- Fixed decoding of PlayStation GameShark cheats. Thanks @leocck (#811).
- Fixed DualShock 4 Bluetooth on macOS 27 and DualSense Bluetooth input decoding. Thanks @skhaz (#767), @BigBossWHD (#735), and @iSkippy (#730).
- OpenEmuARM now backs up changed saves before quitting. Thanks @skhaz (#766, #765).
- The “Still Syncing” prompt now stops repeating after three wait attempts.
