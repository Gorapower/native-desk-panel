# Pending validation and open items

Every open item of this repository, in one place. The client is feature-complete for its scope; what is left is
verification on real platforms, services and devices, a few owner decisions and small follow-ups. Nothing here is
done until someone runs it and records the result (then move the row's status in
[feature-matrix.md](feature-matrix.md) and delete the item here).

**Needs** says who can start it: **owner** (hardware, an account, an entitlement or a decision only the owner can
give) or **agent** (an agent can do it alone, given the go-ahead to spend the time). How to build, test and run the
fake or stock agent: [AGENTS.md › Proof](../AGENTS.md#proof). What has been verified so far:
[verification.md](verification.md).

## Summary

| ID | Item | Needs |
| --- | --- | --- |
| [V-1](#v-1-stock-windows-agent) | Stock Windows agent | owner: a Windows VM |
| [V-2](#v-2-stock-macos-agent) | Stock macOS agent | owner: a spare Mac or macOS user, two permission prompts |
| [V-3](#v-3-live-services) | Live services: integrations, desktop audio, coding agents, charge switching | agent for the local part; owner for accounts and devices |
| [V-4](#v-4-trackpad-on-a-real-pointer) | Trackpad on a real pointer | agent on Linux (throwaway X session); owner for macOS (V-2) |
| [V-5](#v-5-tailscale-transport) | Tailscale transport | owner: a tailnet |
| [V-6](#v-6-physical-devices) | Physical iPhone and iPad checks | owner: devices and signing |
| [P2-V1](#p2-v1-real-mac-plus-linux-pair-on-the-ipad) | The owner's Mac plus Linux pair on the physical iPad | owner |
| [P2-V2](#p2-v2-second-window-on-a-physical-ipad) | A second window on a physical iPad | owner: the iPad |
| [P2-V3](#p2-v3-voiceover-pass) | VoiceOver pass over the app, starting with All Computers | agent (Simulator) or owner (device) |
| [O-1](#o-1-multicast-entitlement) | Apple's multicast entitlement for Wake-on-LAN broadcasts | owner: request from Apple |
| [O-2](#o-2-translation-review) | Native-speaker review of about 362 low-confidence translations (+ 53 later texts) | owner: translators |
| [D-1](#d-1-failover-health) | Failover from cached health or fresh probes | owner: decision |
| [D-2](#d-2-cable-wins-only-when-nothing-is-chosen) | Cable computer wins only when nothing is chosen | owner: decision |
| [D-3](#d-3-approval-send-reservation-durability) | Approval send reservation survives a kill | agent (XS) |
| [D-4](#d-4-small-notes-from-the-build) | Small notes from the build | agent |
| [S-1](#s-1-scope-of-the-supported-claim) | Scope: accept fixture-proven and pending rows as the supported claim | owner: decision |
| [FU-1](#fu-1-agentimagecache-never-retries-a-failed-picture) | `AgentImageCache` never retries a failed picture | agent (S) |
| [FU-2](#fu-2-automatic-address-search-rotation) | Automatic address search does not rotate past two hosts | agent (S) |
| [FU-3](#fu-3-two-ipad-windows-share-the-screen-hardware) | Two iPad windows: screen hardware follows the last panel shown | owner: decision |
| [FU-4](#fu-4-timing-sensitive-tests) | Two timing-sensitive tests failed once under load | agent |
| [FU-5](#fu-5-album-art-tint-on-the-panel-background) | Album-art tint of the panel background | agent (S) |
| [FU-6](#fu-6-clock-weather-read-under-the-night-screen) | Clock weather read paused under the night screen, not observed | agent (XS) |
| [FU-7](#fu-7-forgetting-the-shown-computer-can-end-the-app) | Forgetting the computer on screen ends the app | agent (S) |
| [INV-8](#inv-8-accessory-notifications) | Accessory Notifications as a route for phone notifications | agent (reading), owner (decision) |

## Validation on real platforms

### V-1 Stock Windows agent

**What.** Rows only a Windows agent provides are fixture-proven from the agent's C# records, never run: App console,
per-app audio and ducking, power plans, virtual desktops, window layouts, services, MIDI and Voicemeeter, clipboard
history, the screen camera, Discord screen share, Windows media player switching.

**Needs (owner).** A disposable Windows 10/11 x64 VM (or arm64 with `PhoneBoxAgent-<v>-win-arm64.zip`) on the Mac's
LAN; the owner provides the licence and VM host, an agent can then run it over SSH or WinRM. Use the portable
`PhoneBoxAgent-0.10.19-win-x64.zip`, not `PhoneBox-0.10.19-win-x64-setup.exe` (it installs and auto-starts). The
agent keeps its settings in `%APPDATA%\PhoneBox` and its log in `%LOCALAPPDATA%\PhoneBox` (`AppPaths.cs`); Windows
resolves those through the user profile, so isolation means a VM or a separate local user, never the owner's
account. A firewall rule for the LAN port. For the rows: an audio output (a virtual device is enough) and two programs
playing sound, two monitors or a virtual display, Voicemeeter and a virtual MIDI port (loopMIDI), a harmless service
to start and stop, Discord (V-3 account). Power plans and desktops are switched only inside the VM.

**Check.** The stock procedure of [AGENTS.md › Proof › 4](../AGENTS.md#4-stock-agent-isolated-linux) with that
release: checksum against `SHA256SUMS-<v>.txt`, a first start to write the config, `lan.enabled: true` with its own
port, `update.auto: false`, only the harmless marker shortcuts listed there (with Windows commands), then the four
stock tests (`StockAgentIntegrationTests`, `StockDeckIntegrationTests`, `StockPhoneIntegrationTests`,
`StockIntegrationsTests`) from the Mac with a pairing link, plus both simulators paired to it for the rows only a
screen shows (`--config` equivalents: the System, Deck and Streaming pages).

### V-2 Stock macOS agent

**What.** The macOS phone bridge (MB-1, MB-2, MB-4: Mac clipboard to the phone, Paste and the Share extension to the
Mac) and the trackpad's macOS-only gestures (swipe, spread, pinch) are checked only against the fake agent and
fixtures written from `A/BridgeApi.cs`.

**Needs (owner).** `PhoneBoxAgent-0.10.19-osx-arm64.zip` (not the `.dmg`), quarantine attribute removed, run as a
separate macOS user or on a spare Mac: the bridge reads and writes the logged-in user's pasteboard and the trackpad
drives that user's pointer, so on the shared Mac it would be the owner's clipboard and mouse. The agent keeps settings
and log in `~/Library/Application Support/PhoneBox`. Its ports must differ from the fork agent already running on the
Mac (8765, 8766): `--port 18765` and LAN port 18766. macOS asks for Local Network access (keep the process attached
to its ssh session) and the trackpad needs Accessibility permission, which only someone at that user's desktop can
grant.

The trackpad's control may be turned on only for this isolated agent in that separate user session (as for V-4), never
on the owner's session.

**Check.** As V-1, plus on a simulator: copy on that Mac user's session → the device's clipboard; **Paste** and the
Share extension → that Mac's clipboard; the bridge switch off → "Off on Computer".

### V-3 Live services

**What.** The S9 and S10 integrations are checked against stock off-states and refusals and against the fake agent,
never against a real service.

| Part | Services | Needs |
| --- | --- | --- |
| Local | Docker or Podman with real containers and the agent's `control` on; Home Assistant entities, toggles and its dashboard in the web view; an MQTT broker (subscriptions, buttons, toggles, sliders); website checks; Klipper/Moonraker and OctoPrint; an ICS calendar; a photo folder | **agent**: each runs locally on Linux (containers or files) next to the isolated stock Linux agent |
| Accounts | Slack (user token); GitHub (`gh` signed in: review requests, CI; stars from api.github.com); Discord (voice, mute, deafen, join, input mode, soundboard, chat; screen share on Windows); OBS Studio with obs-websocket (scenes, mixer, sources, recording, streaming, replay buffer, virtual camera); Spotify (an account in a Development Mode app: queue, library pages, saving, playing, covers from `i.scdn.co`); Plex with Caldera Amp (queue, playlists); Steam (Web API key, library, games from other launchers); Bambu Lab printers; IP cameras through ffmpeg; an Immich album | **owner**: the accounts, tokens and devices; nothing of the owner's is used without them |
| Desktop audio | Audio deck with real devices and meters (CD-7), push-to-talk with a real microphone (CD-8), emergency mute (CD-9), media deck with a real player (CD-10), listening to the PC's audio from PipeWire or Windows (CD-18); the stock run had no audio backend | **agent** on Linux (a throwaway session with PipeWire or PulseAudio and a test tone); Windows parts with V-1 |
| Coding agents | Real coding sessions (IN-AI-1) and quota providers (IN-AI-4); approvals are already checked with synthetic hook requests | **owner**: the coding-agent accounts; run only harmless prompts |
| Charge guard | The switching itself (a smart plug or shortcuts) and the power-back-on when the phone goes silent (PH-11); the battery report is verified | **owner**: a smart plug or switch the agent can drive, with a phone (V-6) |

**Check.** Configure the service in the isolated stock agent, pair a simulator, put the widgets on a page
(`synthetic/config/agent-fed.json` and `synthetic/config/streaming.json` show which), and confirm reads, each
command once (agent log) and the refusal states. Never act on the owner's own accounts without asking.

### V-4 Trackpad on a real pointer

**What.** The trackpad's messages are recorded by the fake agent; a stock agent was seen only refusing them (control
off). Nothing has moved a real pointer.

**Needs.** Linux (**agent**): the isolated stock Linux agent in a throwaway X session (Xvfb or a disposable VM) with
`xdotool`, which the Linux agent drives the pointer with (`KeySender.cs`), and the trackpad's `control: true` on
that isolated test agent only. Never pair the app with any other agent whose trackpad has control on, and never the
owner's desktop. macOS gestures stay with V-2.

**Check.** Drag, tap, two-finger scroll and the left bar's buttons on a simulator; read the pointer back with
`xdotool getmouselocation` and watch for clicks in a test window.

### V-5 Tailscale transport

**What.** PT-5: a pinned request over a Tailscale (100.64.0.0/10) address, and the host's **Answering at** showing it.
Tailscale addresses are accepted and tested in unit tests but were never exercised.

**Needs (owner).** A tailnet with an agent and either a phone or the Mac running the Simulator on it.

**Check.** Pair over the LAN, then take the LAN address away (or leave the LAN) so only the tailnet address answers;
the Connection screen shows that address and the panel stays live.

### V-6 Physical devices

**What.** Everything whose core needs real hardware (the matrix's **Pending device** rows): QR scanning; a real USB
cable with usbmuxd on macOS, Linux and Windows hosts (the relay itself is verified with a simulated dialer); the
Local Network permission wait during pairing; keep-awake and the Auto-Lock release after standby; real screen
brightness and its restore; the night torch lit without a camera prompt; proximity wake on an iPhone; Guided Access
and Single App Mode on a supervised device; the microphone and speech recognition prompts, on-device dictation;
haptics on an iPhone (including the trackpad's); the notification chime, a custom notification sound from
`GET /api/sound/notify` and the approval sound; a real battery level and charging state, and the battery reminder
during a real USB cable session; `power` standby with a real charger; Wake-on-LAN of a sleeping machine (direct
packet; broadcast needs O-1).

A stock agent sends `standby: "off"` to every iOS client, so the standby checks (Auto-Lock release, `power` standby)
need the fake agent: `--config synthetic/display/display-behavior.json` (data standby with a 10 s grace) or a copy with
`display.standby` set to `"power"`.

**Needs (owner).** An iPhone and an iPad, and signing. The owner's iPad Pro already runs a personal-team build: that
build has no App Group, so the hosts' Keychain items stay in the app's own group and the Share extension cannot see
the paired computers (MB-2's share-sheet path does not work there). It is paired with the Gorapower/phonebox fork
(reports 0.11.0); start V-6 against a stock agent.

**Check.** Each item on the device, recording what was seen; wake only the fixture MAC or a machine set up for it.

### P2-V1 Real Mac plus Linux pair on the iPad

**What.** All Computers with the owner's real computers: both cards live for a working day, a stale and an offline
period on each, each computer's favorite reaching only that computer (pick harmless shortcuts first), the cable route
on one while the other is on Wi-Fi.

**Needs (owner).** The owner's iPad and computers. The Mac's agent is the Gorapower fork (0.11.0), so the stock-agent
claim for that pair rests on the Linux machine running a stock release.

### P2-V2 Second window on a physical iPad

**What.** iPadOS windowing and Stage Manager: two windows side by side, each showing another computer, keep-awake and
brightness owned by the window in front. Also check after an update from a single-window build: SpringBoard may keep
treating the app as single-window ("declined to create a scene") until it restarts, as seen on the simulator.

**Needs (owner).** The iPad. The simulator opened the second scene (log and screenshot) but cannot reach the window
controls.

### P2-V3 VoiceOver pass

**What.** No VoiceOver pass has been made. Start with All Computers (cards read as computer, status, metrics; the
action confirmation names the computer), then pairing, the panel and the approval card.

**Needs.** Agent on the Simulator (Accessibility Inspector or VoiceOver over the Device tools) or the owner on a device.

## Owner items

### O-1 Multicast entitlement

**What.** Wake-on-LAN broadcasts (255.255.255.255 and the subnet broadcast) from a device are refused with
`EHOSTUNREACH` without `com.apple.developer.networking.multicast` (INV-3 in the matrix). The direct packet to the
computer's own address needs no entitlement but wakes it only while its hardware address is still known (ARP cache,
NIC ARP offload).

**Needs (owner).** Request the entitlement from Apple, then add it to the app's entitlements in `project.yml`.

**Check.** On a device (V-6): **Wake** on an offline computer set up for Wake-on-LAN; listen for the packets on the
Mac (a UDP socket on `0.0.0.0:9` in an attached ssh session).

### O-2 Translation review

**What** (also listed as P2-V4 for the All Computers texts). The catalog is complete in 24 languages (`python3 Tools/l10n/l10n.py check`: 0 problems), but about 362
texts were machine-translated with low confidence. They are listed, with the reason for each doubt, in
[translation-doubts.md](translation-doubts.md). The 53 texts added for All Computers were made the same way in all 23
languages and are not in that list.

**Needs (owner).** Native speakers. Apply fixes with `Tools/l10n/l10n.py apply` (AGENTS.md › Localization).

### D-1 Failover health

**What.** Open reviewer dispute (PR 5). `HostPicker` decides failover (MC-3) from the health each host's own
connection already keeps (its stream and poll) and never sends a probe of its own; the reviewer asked for fresh
probes, as the upstream iOS client does (`AgentClient` probes the other computers on the `Failover` schedule).
Trade-off: no request ever goes to a computer only because of the picker, and none is resent elsewhere, but "answers"
can be as old as that host's poll interval. Unit-tested (`MultiComputerTests`) and shown on the simulators. Applies
only to a window that shows one computer; All Computers never fails over.

**Needs (owner).** Accept the cached-health design or ask for probes.

### D-2 Cable wins only when nothing is chosen

**What.** Upstream switches to the computer on the USB cable and disables the picker while it is plugged in. Here a
window keeps an explicit choice and the cable computer is shown only when none was made (`RootView`); neither the
title menu nor the Computers widget is disabled. With All Computers shown, the cable computer never takes over the
window; its card shows the route. This follows the host-scoped, per-window model.

**Needs (owner).** Confirm or change.

### S-1 Scope of the supported claim

**What.** The phase 1 gate review rated every row from evidence; many stay **Fixture-proven**, **Pending device** or
**Pending real host** until V-1 to V-6 run. Phase 2 was built on top without settling this.

**Needs (owner).** Either accept those rows as they are for the supported claim, or narrow the claim (README and
the matrix) until they are verified.

## Follow-ups an agent can do

### D-3 Approval send reservation durability

An answer is reserved in the host's `HostLocalStore` before it is sent, so a relaunch does not send it again. The store
is `UserDefaults`, whose writes are not flushed synchronously: if the app is killed between the tap and the system's
flush, the reservation can be lost and the card, if the agent still lists it, is shown again after relaunch (a second
tap would send a second answer). Fix: a file write with `fsync` before the send (XS), with a test that reloads the
store.

### D-4 Small notes from the build

- Pinning turned back on while a disable request is still out can stay unpinned until the next activation (needs
  `display.pin` flipped twice within one Guided Access round-trip; `PanelDisplayController`).
- The Home Assistant dashboard's web view takes horizontal swipes over it (like the upstream panel's frame); swipe
  elsewhere on the page to turn it. Decide whether to keep.
- The `auto` page bar mode and the rules pause button were not exercised against a live agent on the simulators (the
  pause is unit-tested against recorded stock answers). Check: run both against the isolated stock Linux agent.

### FU-1 AgentImageCache never retries a failed picture

`AgentImageCache` (`App/Sources/Widgets/Streaming/ServiceCommon.swift`) never retries a picture that failed to load
once: an avatar, cover or logo stays as initials until the app restarts. Fix: keep the failure time and retry after a
minute, with a test through a fake host.

### FU-2 Automatic address search rotation

The opt-in automatic address search takes turns only between the two hosts it searched last
(`HostRegistry.searchAutomaticallyIfNeeded` skips just the last one): with three or more computers unreachable at once
while All Computers is shown, the third is not searched until one of the others answers. Fix: rotate through the list
after the last searched host, with a test of three unreachable hosts.

### FU-3 Two iPad windows share the screen hardware

With two iPad windows both showing pages, keep-awake, brightness, torch and orientation are driven by the panel that
appeared last (`ScreenHardware.claim`), and the status bar setting is app-wide. Decide whether the window in front
should take over instead; check on the device with P2-V2.

### FU-4 Timing-sensitive tests

`PhoneTests.testKeysGoOutInOrderWithModifiersReleased` failed once under heavy Mac load (sim-test) and passed on
re-runs. Make it independent of wall-clock timing if it fails again.

### FU-5 Album-art tint on the panel background

Upstream tints the panel background with the album colour of what is playing (DS-14). Here only the Now Playing
widget tints its own card (`NowPlayingWidget`, `look.artTint`). Fix: let the panel backdrop (`App/Sources/Display/`)
take the colour of the host's current art while the setting is on, with a screenshot on both simulators.

### FU-6 Clock weather read under the night screen

The clock's weather line stops its read under the night screen through the same `panelCovered` switch as the camera,
but that request was not observed on its own (the camera's polling was: 0 requests in 10 s under the night screen, on
the iPhone only). Check: the fake agent's night rule (`rule/on?id=bedtime`) with a clock on the page and a proxy or log
of the phone's Open-Meteo requests.

### FU-7 Forgetting the shown computer can end the app

Forgetting the computer whose panel is on screen (Connection › Options › Forget, or the iPad sidebar's menu) ended the
app on the iPhone and iPad Simulators (iOS 27.3), before and after the restyle of the app's screens:
`NSGenericException: Task created in a session that has been invalidated`, from `PinnedSession.send`. A read of a widget
still on screen starts after `HostRegistry` invalidated the connection's sessions. The computer is forgotten correctly;
the app opens without it. Fix: let `PinnedSession` refuse a request with an error once `invalidate()` was called, with a
unit test.

### INV-8 Accessory Notifications

[Accessory Notifications](https://developer.apple.com/documentation/accessorynotifications) (iOS 26.5+, EU devices,
iPhone only) forwards notification content to an accessory companion app's extension with the user's consent. Check
whether a desktop agent can count as the "accessory" under its terms and transport. Even if so, it is EU-only, so
iOS exception EX-1 (phone notifications on the Mac) stays for everyone else.

## Matrix rows waiting on these items

Generated from the **Status** column of [feature-matrix.md](feature-matrix.md) when this file was written; the matrix
is authoritative.

- **Pending real host** (V-3, or V-4 for the trackpad and V-5 for Tailscale): PT-5, CD-7, CD-8, CD-9, CD-10, CD-13, CD-14, CD-15, CD-16, CD-18, IN-AI-1, IN-AI-4, IN-GH, IN-DOCKER, IN-HA, IN-MQTT, IN-DISCORD, IN-OBS, IN-MISC-1, IN-MISC-2, IN-MISC-3, IN-MISC-4, IN-MISC-5, PH-11, `slack`, `ha`, `hadash`, `klipper`, `bambu`, `octoprint`, `websites`, `mqtt`, `camera`, `nextup`, `agenda`, `photos`, `trackpad`, `docker`, `discord`, `discord-bar`, `discord-chat`, `discord-pings`, `steam`, `steam-activity`, `steam-library`, `obs`, `github`, `github-stars`, `playlists`, `obs-mixer`, `obs-scenes`, `obs-sources`, `obs-recording`, `obs-replay`, `obs-transition`, `obs-camera`, `media-queue`, `spotify-library`, `plex-queue`, `plex-playlists`, `media-favorites`.
- **Pending device** (V-6; P2-5 is P2-V2): P2-5, PT-1, PT-7, PT-9, CD-13, EV-4, DS-1, DS-2, DS-7, DS-8, DS-10, DS-16, DS-18, DS-22, MC-4, MC-5, PH-1, PH-2, PH-3, PH-4, `battery`, `dictate`, `chargecare`.
- **Pending real host** on Windows only (V-1): IN-MISC-6, `clipboard` (clipboard history).
- **Fixture-proven** rows that only a Windows or macOS agent provides wait for V-1 and V-2.

## Outside this repository

- AI sessions numbers seen on the owner's iPad with the fork agent: the iOS side is fixed and tested
  (`SessionsFeedLiveTests`); what remains is on the agent side (the fork's `T3Sessions.cs` drops a project's rows while
  its `thread list` fails, and keeps a probed `waiting` until the thread's next probe). Not this repository's work.
- Signing and TestFlight distribution are not set up.
