cask "openemu-silicon" do
  version "2.3.1"
  sha256 "821962504be5025112f1e132028fa52dbdfba7e704256817f3fecff51c79cf5c"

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
