cask "aeroswipe" do
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/drumandbytes/aeroswipe-swift/releases/download/v#{version}/AeroSwipe-#{version}.zip"
  name "AeroSwipe"
  desc "Swipe between AeroSpace workspaces with three fingers, per monitor"
  homepage "https://github.com/drumandbytes/aeroswipe-swift"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "AeroSwipe.app"
  binary "#{appdir}/AeroSwipe.app/Contents/MacOS/aeroswipe"
end
