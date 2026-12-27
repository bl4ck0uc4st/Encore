cask "encore" do
  version "1.3.0"
  sha256 "4e32b2ffa21ab49d8226ee10972dece1162c79d83c2697882ad337f6dfcd6780"

  url "https://github.com/bl4ck0uc4st/Encore/releases/download/v#{version}/Encore-source.zip"
  name "Encore"
  desc "Save, trim and play video and audio"
  homepage "https://github.com/bl4ck0uc4st/Encore"

  auto_updates true
  depends_on macos: :sonoma

  # Build in the staging area. Homebrew handles the final move and any existing app.
  installer script: {
    executable: "Encore/build.sh",
    args:       ["--temporary"],
  }
  app "Encore/build/Encore.app"
end
