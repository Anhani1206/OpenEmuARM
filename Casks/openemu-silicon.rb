cask "openemu-silicon" do
  version "2.3.1"
  sha256 "e4a34a1e25388b7ac3a14c11a523b182a71b31db138c707377317d030cf8ced8"

  url "https://github.com/Anhani1206/OpenEmuARM/releases/download/v#{version}/OpenEmuARM.dmg"
  name "OpenEmuARM"
  desc "Native Apple Silicon port of the OpenEmu multi-system emulator"
  homepage "https://github.com/Anhani1206/OpenEmuARM"

  livecheck do
    url "https://raw.githubusercontent.com/Anhani1206/OpenEmuARM/main/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: :big_sur

  app "OpenEmu.app"

  zap trash: [
    "~/Library/Application Support/OpenEmu",
    "~/Library/Application Support/org.openemu.OEXPCCAgent.Agents",
    "~/Library/Caches/org.openemu.OpenEmu",
    "~/Library/HTTPStorages/org.openemu.OpenEmu",
    "~/Library/HTTPStorages/org.openemu.OpenEmu.binarycookies",
    "~/Library/Preferences/org.openemu.OpenEmu.plist",
    "~/Library/Saved Application State/org.openemu.OpenEmu.savedState",
  ]
end
