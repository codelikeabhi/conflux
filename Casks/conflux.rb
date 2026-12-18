cask "conflux" do
  version "1.5.0"
  sha256 "837a9443823f42a90aee0dcc9f3ce0946abbf16b8349e7eef4e9b54b718baf3c"

  url "https://github.com/codelikeabhi/conflux/releases/download/v#{version}/Conflux-#{version}-macOS-arm64.zip"
  name "Conflux"
  desc "Switch monitor inputs with Bluetooth devices or keyboard shortcuts"
  homepage "https://github.com/codelikeabhi/conflux"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Conflux.app"
  binary "conflux"

  caveats <<~EOS
    This preview is ad hoc signed and has not been notarized by Apple.
    Open Conflux from Applications. Its controls appear in the menu bar.
    The conflux command-line tool supports the LG 34U640B profile only.
  EOS
end
