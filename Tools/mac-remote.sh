#!/usr/bin/env bash
# Build and test on a Mac over SSH from a machine without Xcode (see AGENTS.md › Proof).
#
#   Tools/mac-remote.sh sync        rsync this checkout to the Mac
#   Tools/mac-remote.sh kit-test    swift test for DeskPanelKit on macOS (no simulator)
#   Tools/mac-remote.sh sim-test    optional: xcodebuild test for DeskPanelKit on the iPhone Simulator
#   Tools/mac-remote.sh app-test    xcodebuild test for the app-hosted tests (Keychain) on the iPhone Simulator
#   Tools/mac-remote.sh build       xcodegen + xcodebuild the app for the Simulator
#   Tools/mac-remote.sh install     install the built app on both proof simulators (boots them headless)
#   Tools/mac-remote.sh all         sync, kit-test, app-test, build (the required path)
#
# Environment: MAC_HOST (default gora-macmini), REMOTE_DIR (default /Volumes/Work/Worktrees/remote-builds/
# native-desk-panel/<branch>, on the Mac's external volume; the checkout, `.build` and every DerivedData this script
# makes stay under it, and it refuses to run when /Volumes/Work is not mounted rather than use the internal disk),
# IPHONE_SIM / IPAD_SIM (simulator UDIDs), NDP_STOCK_PAIR_LINK (passed to kit-test for the stock agent test).
# Only headless commands run on the Mac, and never two xcodebuilds at once.
set -euo pipefail

cd "$(dirname "$0")/.."
MAC_HOST="${MAC_HOST:-gora-macmini}"
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo detached)"
WORK_VOLUME="/Volumes/Work"
REMOTE_DIR="${REMOTE_DIR:-${WORK_VOLUME}/Worktrees/remote-builds/native-desk-panel/${BRANCH}}"
IPHONE_SIM="${IPHONE_SIM:-EEAC0A19-16A2-4B9D-877C-A3F4CEDF6914}"   # iPhone 18 Pro, iOS 27.3 (shared)
IPAD_SIM="${IPAD_SIM:-1FB79CDE-D33C-40FF-BE90-728985CE2235}"       # iPad Air 13-inch (M4), iOS 27.3 (shared)
APP_PATH="build/app/Build/Products/Debug-iphonesimulator/NativeDeskPanel.app"

# The staging tree lives on the external volume: stop with a clear message when it is not mounted, instead of
# creating the directory on the internal disk under an empty /Volumes/Work.
require_volume() {
  case "$REMOTE_DIR" in
    "$WORK_VOLUME"/*) ;;
    *) return 0 ;;
  esac
  if ! ssh -o BatchMode=yes "$MAC_HOST" "mount | grep -q ' on $WORK_VOLUME '"; then
    echo "error: $WORK_VOLUME is not mounted on $MAC_HOST; mount it (or set REMOTE_DIR) and try again" >&2
    exit 69
  fi
}

remote() {
  require_volume
  ssh -o BatchMode=yes "$MAC_HOST" "export PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH; set -euo pipefail; cd \"$REMOTE_DIR\"; $*"
}

ensure_idle() {
  # The T3 Device tools keep their own XCTest runner (AgentDeviceRunner) alive; that one does not count.
  if ssh -o BatchMode=yes "$MAC_HOST" 'pgrep -fl xcodebuild | grep -v AgentDeviceRunner | grep -q .'; then
    echo "error: another xcodebuild is running on $MAC_HOST; try again later" >&2
    exit 75
  fi
}

sync() {
  require_volume
  ssh -o BatchMode=yes "$MAC_HOST" "mkdir -p \"$REMOTE_DIR\""
  rsync -az --delete \
    --exclude .git --exclude build --exclude '*.xcodeproj' --exclude .build --exclude .swiftpm \
    --exclude 'Tools/fake-agent/.state' --exclude '__pycache__' \
    ./ "$MAC_HOST:$REMOTE_DIR/"
  echo "synced to $MAC_HOST:$REMOTE_DIR"
}

kit_test() {
  ensure_idle
  remote "cd Packages/DeskPanelKit && NDP_STOCK_PAIR_LINK='${NDP_STOCK_PAIR_LINK:-}' swift test 2>&1 | tail -n 80"
}

sim_test() {
  ensure_idle
  remote "cd Packages/DeskPanelKit && xcodebuild test -quiet -scheme DeskPanelKit \
    -destination 'platform=iOS Simulator,id=$IPHONE_SIM' -derivedDataPath ../../build/kit 2>&1 | tail -n 80"
}

app_test() {
  ensure_idle
  remote "xcodegen generate --quiet && xcodebuild test -quiet -project NativeDeskPanel.xcodeproj -scheme NativeDeskPanel \
    -destination 'platform=iOS Simulator,id=$IPHONE_SIM' -derivedDataPath build/app 2>&1 | tail -n 80"
}

build() {
  ensure_idle
  remote "xcodegen generate --quiet && xcodebuild build -quiet -project NativeDeskPanel.xcodeproj -scheme NativeDeskPanel \
    -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/app 2>&1 | tail -n 80 && ls -d $APP_PATH"
}

install() {
  for sim in "$IPHONE_SIM" "$IPAD_SIM"; do
    remote "xcrun simctl bootstatus $sim -b >/dev/null && xcrun simctl install $sim $APP_PATH && echo installed on $sim"
  done
}

case "${1:-}" in
  sync) sync ;;
  kit-test) kit_test ;;
  sim-test) sim_test ;;
  app-test) app_test ;;
  build) build ;;
  install) install ;;
  all) sync; kit_test; app_test; build ;;
  *) sed -n '2,15p' "$0"; exit 64 ;;
esac
