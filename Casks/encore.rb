cask "encore" do
  version "1.3.1"
  sha256 "720696f4f5915428f1d3e1ae61be2a9986c9cc42506fd15a0247984290a5bec2"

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
