cask "conflux" do
  version "1.8.0"
  sha256 "b64cb595597d30e132ac1b55929365c138bae21dddb4368090c3a1b55843f947"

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
