#!/usr/bin/env bash
# Build and test on the Mac, over SSH from a machine without Xcode or directly on it (see AGENTS.md › Proof).
#
#   Tools/mac-remote.sh sync        rsync this checkout to the Mac
#   Tools/mac-remote.sh kit-test    swift test for DeskPanelKit on macOS (no simulator)
#   Tools/mac-remote.sh sim-test    optional: xcodebuild test for DeskPanelKit on the iPhone Simulator
#   Tools/mac-remote.sh app-test    xcodebuild test for the app-hosted tests (Keychain) on the iPhone Simulator
#   Tools/mac-remote.sh build       xcodegen + xcodebuild the app for the Simulator
#   Tools/mac-remote.sh install     install the built app on a phone and a tablet (boots them headless)
#   Tools/mac-remote.sh all         sync, kit-test, app-test, build (the required path)
#
# Environment: MAC_HOST (default gora-macmini), REMOTE_DIR (default /Volumes/Work/Worktrees/remote-builds/
# native-desk-panel/<branch>, on the Mac's external volume; the checkout, `.build` and every DerivedData this script
# makes stay under it, and it refuses to run when /Volumes/Work is not mounted rather than use the internal disk),
# NDP_STOCK_PAIR_LINK (passed to kit-test for the stock agent test), IPHONE_SIM / IPAD_SIM (see below).
# sim-test and app-test lease a phone from the Mac's simulator pool (~/.local/bin/ios-pool), install a phone and a
# tablet; each is shut down and released when the command ends. To keep a device, lease it yourself and pass its UDID
# as IPHONE_SIM / IPAD_SIM: it is used as it is and left booted and leased (with-sims.sh).
# Only headless commands run on the Mac, and never two xcodebuilds at once.
set -euo pipefail

cd "$(dirname "$0")/.."
MAC_HOST="${MAC_HOST:-gora-macmini}"
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo detached)"
WORK_VOLUME="/Volumes/Work"
REMOTE_DIR="${REMOTE_DIR:-${WORK_VOLUME}/Worktrees/remote-builds/native-desk-panel/${BRANCH}}"
APP_PATH="build/app/Build/Products/Debug-iphonesimulator/NativeDeskPanel.app"

# Runs a command line on the Mac: directly when this is that Mac (it cannot SSH to itself), else over SSH.
lower() { tr '[:upper:]' '[:lower:]'; }
LOCAL=""
if [ "$(scutil --get LocalHostName 2>/dev/null | lower)" = "$(echo "$MAC_HOST" | lower)" ]; then LOCAL=1; fi
on_mac() {
  if [ -n "$LOCAL" ]; then bash -c "$1"; else ssh -o BatchMode=yes "$MAC_HOST" "$1"; fi
}

# The staging tree lives on the external volume: stop with a clear message when it is not mounted, instead of
# creating the directory on the internal disk under an empty /Volumes/Work.
require_volume() {
  case "$REMOTE_DIR" in
    "$WORK_VOLUME"/*) ;;
    *) return 0 ;;
  esac
  if ! on_mac "mount | grep -q ' on $WORK_VOLUME '"; then
    echo "error: $WORK_VOLUME is not mounted on $MAC_HOST; mount it (or set REMOTE_DIR) and try again" >&2
    exit 69
  fi
}

remote() {
  require_volume
  on_mac "export PATH=/opt/homebrew/bin:/usr/local/bin:\$PATH; set -euo pipefail; cd \"$REMOTE_DIR\"; $*"
}

# Runs "$1" with leased simulators; the other arguments are with-sims.sh's (phone=…, tablet=…).
with_sims() {
  local command="$1" want pipe job rc=0; shift
  for want in "$@"; do
    [[ ${want#*=} =~ ^([0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12})?$ ]] ||
      { echo "error: IPHONE_SIM / IPAD_SIM must be the UDID of a simulator you leased, not '${want#*=}'" >&2; exit 64; }
  done
  # with-sims.sh stops and cleans up when its stdin closes, so this shell alone holds the write end.
  pipe="$(mktemp -d)"; mkfifo "$pipe/stdin"; exec 9<>"$pipe/stdin" 8<"$pipe/stdin"; rm -r "$pipe"
  { exec 9>&-; remote "exec bash Tools/with-sims.sh $* $(printf %q "$command")"; } <&8 8<&- &
  job=$!
  trap 'trap "" HUP INT TERM; echo "stopping: waiting for the simulator cleanup" >&2; exec 9>&-; wait $job; exit 143' HUP INT TERM
  wait $job || rc=$?
  trap - HUP INT TERM
  exec 9>&- 8<&-
  return $rc
}

# The T3 Device tools keep their own XCTest runner (AgentDeviceRunner) alive; that one does not count.
IDLE='if [ -n "$(pgrep -x xcodebuild | xargs -I{} ps -o command= -p {} | grep -v AgentDeviceRunner)" ]; then
  echo "error: another xcodebuild is running on this Mac; try again later" >&2; exit 75; fi'
ensure_idle() { on_mac "$IDLE"; }

sync() {
  require_volume
  on_mac "mkdir -p \"$REMOTE_DIR\""
  local target="$REMOTE_DIR/"
  [ -n "$LOCAL" ] || target="$MAC_HOST:$target"
  rsync -az --delete \
    --exclude .git --exclude build --exclude '*.xcodeproj' --exclude .build --exclude .swiftpm \
    --exclude 'Tools/fake-agent/.state' --exclude '__pycache__' \
    ./ "$target"
  echo "synced to $MAC_HOST:$REMOTE_DIR"
}

kit_test() {
  ensure_idle
  remote "cd Packages/DeskPanelKit && NDP_STOCK_PAIR_LINK='${NDP_STOCK_PAIR_LINK:-}' swift test 2>&1 | tail -n 80"
}

# The Mac is checked again once a device is leased, which can take 90 seconds.
sim_test() {
  ensure_idle
  with_sims "$IDLE; cd Packages/DeskPanelKit && xcodebuild test -quiet -scheme DeskPanelKit -parallel-testing-enabled NO \
    -destination \"platform=iOS Simulator,id=\$IPHONE_SIM\" -derivedDataPath ../../build/kit 2>&1 | tail -n 80" \
    "phone=${IPHONE_SIM:-}"
}

app_test() {
  ensure_idle
  with_sims "$IDLE; xcodegen generate --quiet && xcodebuild test -quiet -project NativeDeskPanel.xcodeproj \
    -scheme NativeDeskPanel -parallel-testing-enabled NO \
    -destination \"platform=iOS Simulator,id=\$IPHONE_SIM\" -derivedDataPath build/app 2>&1 | tail -n 80" \
    "phone=${IPHONE_SIM:-}"
}

build() {
  ensure_idle
  remote "xcodegen generate --quiet && xcodebuild build -quiet -project NativeDeskPanel.xcodeproj -scheme NativeDeskPanel \
    -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build/app 2>&1 | tail -n 80 && ls -d $APP_PATH"
}

install() {
  with_sims "for sim in \$IPHONE_SIM \$IPAD_SIM; do
    xcrun simctl bootstatus \$sim -b >/dev/null; xcrun simctl install \$sim $APP_PATH; echo installed on \$sim; done" \
    "phone=${IPHONE_SIM:-}" "tablet=${IPAD_SIM:-}"
}

case "${1:-}" in
  sync) sync ;;
  kit-test) kit_test ;;
  sim-test) sim_test ;;
  app-test) app_test ;;
  build) build ;;
  install) install ;;
  all) sync; kit_test; app_test; build ;;
  *) sed -n '2,/^set /p' "$0" | sed '$d'; exit 64 ;;
esac
