cask "encore" do
  version "1.3.1"
  sha256 "33e4a9f378a4463de945823d2510208631dc0717195a9e59ac352d248f837d52"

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
