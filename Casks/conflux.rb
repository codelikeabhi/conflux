cask "conflux" do
  version "1.7.0"
  sha256 "b8651727f4e2bc033a53e1d33846f56b8d99239365ca7d3473d4a2d6e08d64b7"

  url "https://github.com/codelikeabhi/conflux/releases/download/v#{version}/Conflux-#{version}-macOS-arm64.zip"
  name "Conflux"
  desc "Switch monitor inputs with Bluetooth, USB or keyboard shortcuts"
  homepage "https://github.com/codelikeabhi/conflux"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Conflux.app"
  binary "conflux"

  caveats <<~EOS
    This preview is ad hoc signed and has not been notarized by Apple.
    Open Conflux from Applications. Its controls appear in the menu bar.
    Run conflux --help for compatibility checks and saved workspace commands.
  EOS
end
