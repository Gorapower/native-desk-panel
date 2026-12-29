#!/usr/bin/env bash
# Runs on the Mac, called by mac-remote.sh:  with-sims.sh "phone=<udid or empty>" ["tablet=<udid or empty>"] <command>
#
# Runs <command> with IPHONE_SIM and IPAD_SIM set to simulators from the shared pool (~/.local/bin/ios-pool). For an
# empty udid it takes a lease, and always shuts that device down and gives it back. A udid is a device the caller
# leased: it must be leased to this project, and it is never shut down or released here. The run stops when stdin
# closes, which is how it notices that mac-remote.sh or the SSH connection is gone.
set -euo pipefail
# Its own session, so that whoever ends the caller's process group cannot cut the cleanup short.
[ -n "${WITH_SIMS_SESSION:-}" ] ||
  WITH_SIMS_SESSION=1 exec perl -MPOSIX=setsid -e 'setsid(); exec @ARGV or die $!' "$BASH" "$0" "$@"

POOL="$HOME/.local/bin/ios-pool"
PROJECT=native-desk-panel
owned=() tokens=() booted=' ' child='' watch='' stop=''
say() { echo "with-sims: $*" >&2; }

finish() {
  local rc=$? i try out udid
  trap '' HUP INT TERM; trap - EXIT; set +e
  if [ -n "$child" ]; then
    kill -TERM -- "-$child" 2>/dev/null
    for try in 1 2 3 4 5 6 7 8 9 10; do kill -0 -- "-$child" 2>/dev/null || break; sleep 1; done
    kill -KILL -- "-$child" 2>/dev/null
  fi
  for ((i = 0; i < ${#owned[@]}; i++)); do
    udid=${owned[i]}
    if [[ $booted == *" $udid "* ]]; then
      out=$(perl -e 'alarm 60; exec @ARGV' xcrun simctl shutdown "$udid" 2>&1) || case $out in
        *'current state: Shutdown'*) ;;
        *) say "error: could not shut down $udid: $out"; [ $rc != 0 ] || rc=1 ;;
      esac
    fi
    for try in 1 2 3 4 5; do
      out=$("$POOL" release "${tokens[i]}" 2>&1) && { say "released $udid"; continue 2; }
      sleep 1
    done
    say "error: $udid IS STILL LEASED to $PROJECT, report it to the owner; release failed: ${out//${tokens[i]}/<token>}"
    [ $rc != 0 ] || rc=1
  done
  [ -z "$watch" ] || kill "$watch" 2>/dev/null
  exit $rc
}

[ -x "$POOL" ] || { say "error: $POOL is missing; simulators are only used through it"; exit 69; }
trap '' PIPE
trap finish EXIT
trap 'stop=1' HUP INT TERM  # only noted while leasing: a lease cut off before its token is read would be lost
exec 3<&0 </dev/null
{ read -r _ <&3 || true; kill -TERM $$; } >/dev/null 2>&1 &
watch=$!

command=${*: -1}
set -- "${@:1:$#-1}"
for want in "$@"; do  # refuse before anything is leased
  udid=${want#*=}
  [ -z "$udid" ] || "$POOL" status | awk -v u="$udid" -v p="$PROJECT" '$1 == u && $NF == p { ok = 1 } END { exit !ok }' ||
    { say "error: refusing $udid: ios-pool does not show it leased to $PROJECT"; exit 64; }
done
for want in "$@"; do
  size=${want%%=*} udid=${want#*=}
  if [ -z "$udid" ]; then
    [ -z "$stop" ] || exit 143
    lease=$("$POOL" acquire "$PROJECT" "$size" --wait 90) || { say "error: no $size simulator leased"; exit 75; }
    json='"udid": "([0-9A-F-]{36})".*"token": "([0-9a-f]+)"'
    [[ $lease =~ $json ]] || { say "error: cannot read the ios-pool lease; check ios-pool status and report it"; exit 70; }
    udid=${BASH_REMATCH[1]}
    owned+=("$udid") tokens+=("${BASH_REMATCH[2]}")
    say "leased $udid ($size)"
  fi
  case $size in phone) export IPHONE_SIM="$udid" ;; tablet) export IPAD_SIM="$udid" ;; esac
done
trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
[ -z "$stop" ] || exit 143

for udid in ${owned[@]+"${owned[@]}"}; do
  booted+="$udid "
  out=$(xcrun simctl boot "$udid" 2>&1) || {
    # Somebody else booted it in the meantime: not ours to shut down.
    case $out in *'current state: Boot'*) booted=${booted/ $udid / } ;; esac
    say "error: cannot boot $udid: $out"; exit 1
  }
done

set -m  # the command gets its own process group, so finish can end all of it
"$BASH" -euo pipefail -c "$command" 3<&- &
child=$!
set +m
rc=0; wait "$child" || rc=$?
child=''
exit $rc
