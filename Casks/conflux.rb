cask "conflux" do
  version "1.6.0"
  sha256 "7e11112e9cb48b705837188a91b861399391a4a4a513fa44c66af0f9cdfa281e"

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
