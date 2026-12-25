cask "encore" do
  version "1.2.2"
  sha256 "8cb7e415b4fecae13085e6bb9c0343ebd88f5563c2d5d65caa0afb9cb89ddbd7"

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
