# Third-party notices

Native Desk Panel is MIT-licensed (see LICENSE). It includes code adapted from the projects below; their notices are kept here and in the header of each adapted file.

## PhoneBox

Source: https://github.com/ersinkoc/phonebox (reference: v0.10.13–v0.10.19, `main` at 93f0f1f).

Adapted files:

- `Packages/DeskPanelKit/Sources/DeskPanelKit/Protocol/PairLink.swift` ← `ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/PairLink.swift`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Transport/PinnedSession.swift` ← `ios/PhoneBox/PhoneBox/Networking/PinnedSession.swift`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Pairing/PairingClient.swift` ← `ios/PhoneBox/PhoneBox/Pairing/PairingService.swift`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Stream/EventSequencer.swift` ← `android/app/src/main/assets/www/main.js`
  (event sequencing, restart replay and stale-answer rules)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/USB/USBHandshake.swift` ← `ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/USBHandshake.swift`
  (plus the nonce, HMAC and constant-time helpers of `ios/PhoneBox/PhoneBox/USB/USBLink.swift`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/USB/USBRelay.swift` ← `ios/PhoneBox/PhoneBox/USB/USBLink.swift`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Hosts/Failover.swift` ← `ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/Failover.swift`
- `Packages/DeskPanelKit/Tests/DeskPanelKitTests/FailoverTests.swift` ← `ios/PhoneBox/PhoneBoxKit/Tests/PhoneBoxKitTests/FailoverTests.swift`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Hosts/AddressRules.swift` ← `android/app/src/main/java/net/oxog/phonebox/deskpanel/AgentLink.kt`
  (typed addresses, network search candidates and back-off)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Layout/PanelGrid.swift` ← `android/app/src/main/assets/www/grid.js` and
  `main.js` (`pageLayout`: grid size, placement, portrait packing, upright layouts)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Layout/PanelLayout.swift` and `PanelScene.swift` ←
  `android/app/src/main/assets/www/main.js` (enabled pages, home page, page references, page bar settings, idle
  return) and `agent/PhoneBox.Agent/Config.cs` (page and widget fields)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Layout/WidgetCatalog.swift` ← `agent/PhoneBox.Agent/widgets.json`
  (widget type ids, names and categories)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Events/PageSwitcher.swift` ← `android/app/src/main/assets/www/main.js`
  (calm page switching queue, holds and `back`, idle return request, automatic rotation, page pause)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Events/PanelCommand.swift`, `NotificationInbox.swift` and
  `NotifyFeedback.swift` ← `android/app/src/main/assets/www/main.js` (handleEvent, handleNotify, buzz patterns,
  chime window), `www/tones.js` (tone notes) and `agent/PhoneBox.Agent/PushStore.cs` (targeted `goto`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Stack/SmartStack.swift` ← `android/app/src/main/assets/www/widgets/stack.js`
  (card list, interval, rotation, swipe) and `www/widgets/basic.js` (`pagebuttons` list and columns)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Rules/RuleList.swift` ← `android/app/src/main/assets/www/widgets/pc.js`
  (`rules` widget order) and `agent/PhoneBox.Agent/Config.cs` (RuleConfig)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Deck/DeckRules.swift`, `PushToTalk.swift`, `PowerConfirm.swift` and
  `ListenStream.swift` ← `android/app/src/main/assets/www/widgets/controls.js` (deck widget kinds and action groups,
  audio rows, choosers, meters and peak hold, push-to-talk and power holds, the listen packets) and
  `agent/PhoneBox.Agent/ControlDeck.Leases.cs` (the lease and confirmation windows)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Deck/ShortcutKeys.swift` ← `android/app/src/main/assets/www/widgets/basic.js`
  (shortcut grid, big button, toggle and cycle faces) and `agent/PhoneBox.Agent/Config.cs` (the shortcut fields a phone gets)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Deck/ShortcutValueRunner.swift` ← `android/app/src/main/assets/www/widgets/pc.js`
  (value pacing and the one retry after 429)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/System/SystemMetric.swift` and `SystemFormat.swift` ←
  `android/app/src/main/assets/www/main.js` (`METRICS`, `metricText`, `gpuMem`, `fmtRate`, `swapGb`, `fmtMem`,
  `shortCpu`, `shortGpu`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/System/Processes.swift` ← `android/app/src/main/assets/www/widgets/basic.js`
  (`W.processes`), `widgets/pc.js` (`W.topprocs`), `widgets/helpers.js` (`canKillAnywhere`), `main.js` (process sheet
  and kill) and `agent/PhoneBox.Agent/ProcessMonitor.cs` (records)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/System/ComputerFeeds.swift` ← `widgets/pc.js` (`W.batteries`, `W.apps`)
  and `widgets/basic.js` (`W.command`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/System/AppConsole.swift` ← `widgets/console.js` (`W['app-console']`)
  and `agent/PhoneBox.Agent/AppConsole.cs`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/System/OnAir.swift` ← `widgets/pc.js` (`W.onair`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Appearance/Standby.swift` ←
  `android/app/src/main/java/net/oxog/phonebox/deskpanel/MainActivity.kt` (power standby: silence, grace, reconcile)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Appearance/DisplaySettings.swift`, `NightMode.swift`, `BurnIn.swift` and
  `PhotoRotation.swift` ← `android/app/src/main/assets/www/main.js` (night schedule, AOD, wake times, torch,
  brightness, pixel-shift steps, idle dim, wallpaper and photo background timing) and `agent/PhoneBox.Agent/Config.cs`
  (NightConfig, WallpaperConfig, DisplayConfig, PhotoBgConfig)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Appearance/Theme.swift` (appearance presets and `resolve` only; the
  theme palettes are this project's own) ← `android/app/src/main/assets/www/appearance.js` and
  `agent/PhoneBox.Agent/AppearanceConfig.cs`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/AI/Approval.swift` and `ApprovalQueue.swift` ←
  `agent/PhoneBox.Agent/ApprovalStore.cs` (`Approval`, `Decide`) and `main.js` (permission prompts: `renderApproval`,
  `decide`, `confirmGate`, the Always countdown and the expiry lock)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/AI/CodingSessions.swift` ← `main.js` (`S_ORDER`, `notifyTransitions`)
  and `agent/PhoneBox.Agent/SessionMonitor.cs` (`AgentSession`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/AI/Quotas.swift` ← `main.js` (`paceInfo`, `providersFor`, `quotaWanted`),
  `widgets/basic.js` (`W.quotas`, `W['llama-swap']`), `widgets/pc.js` (`W.quotaring`) and
  `agent/PhoneBox.Agent/QuotaMonitor.cs`, `CodexBar.cs` (records)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Media/MediaPlayhead.swift` ← `android/app/src/main/assets/www/main.js`
  (`mediaPosMs`, `mediaFrom`: counting the position between samples, easing and the seek hold)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Media/Lyrics.swift` ← `android/app/src/main/assets/www/widgets/lyrics.js`
  (`parseLrc`, `lyricAt`, `parsePlayerOffsets`, `offsetFor`, the display states) and `agent/PhoneBox.Agent/LyricsService.cs`
  (LyricsResult)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Media/Spectrum.swift` (band merging, fall and peak caps; the palettes are
  this project's own) ← `android/app/src/main/assets/www/widgets/spectrum.js`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Widgets/Time/Clocks.swift` ← `main.js` (`hour12`, `fmtClock`),
  `widgets/basic.js` (`W.clock`, `W.worldclock`, `W.calendar`, `weekNumber`, `isoWeek`, `W.countdown`) and
  `widgets/time.js` (`W.analog`, `weekStartDay`, `W.progress`, `timeInWords`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Widgets/Time/Timers.swift` and `TimeAlarms.swift` ← `widgets/basic.js`
  (`parsePomodoro`, `W.pomodoro`, `W.focushistory`, focus history) and `widgets/time.js` (`W.timer`, `W.stopwatch`,
  `W.counter`, `W['water-intake']`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Widgets/Time/PrayerTimes.swift` ← `widgets/prayer-times.js`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Widgets/Personal/Personal.swift` ← `widgets/time.js` (`W.breathe`,
  `W.quote`, `QUOTES`), `widgets/pet-mood.js` and `widgets/pet.js` (the faces)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Widgets/Edits/WidgetEdits.swift` ← `agent/PhoneBox.Agent/NoteEdit.cs`,
  `ChecklistEdit.cs`, `Program.cs` (the two routes), `widgets/basic.js` (`W.note`) and `widgets/time.js` (`clItems`,
  `remapTicks`, `W.checklist`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Integrations/` (S9: `Docker.swift`, `GitHub.swift`, `HomeAssistant.swift`, `MQTT.swift`,
  `PushView.swift`, `Slack.swift`, `ClipboardHistory.swift`, `StarsAndSites.swift`, `Printers.swift`,
  `CameraAndPhotos.swift`, `Calendar.swift`, `Steam.swift`) ← `android/app/src/main/assets/www/widgets/pc.js`,
  `basic.js`, `slack.js`, `clipboard.js`, `github-stars.js`, `websites.js`, `klipper.js`, `octoprint.js`, `bambu.js`,
  `camera.js`, `photos.js`, `steam-library.js` and `www/main.js` (`pushView`, `loadCalendar`), with the records of
  `agent/PhoneBox.Agent/DockerMonitor.cs`, `GitHubMonitor.cs`, `HomeAssistant.cs`, `MqttActions.cs`, `SlackMonitor.cs`, `ClipboardHistory.cs`,
  `GitHubStars.cs`, `WebsiteMonitor.cs`, `KlipperMonitor.cs`, `OctoPrintMonitor.cs`, `BambuMonitor.cs`, `CameraFeeds.cs`,
  `PhotoFrame.cs`, `CalendarMonitor.cs`, `SteamMonitor.cs`, `SteamLibrary.cs` and `OtherGames.cs`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Phone/` (S16: `WakeOnLan.swift`, `HostPhone.swift` ←
  `android/app/src/main/java/net/oxog/phonebox/deskpanel/WakePacket.kt`, `AgentLink.kt` and `www/main.js` (the wake
  button, `reportBattery`); `PhoneBattery.swift` ← `www/widgets/pc.js` (`W.battery`, `W.chargecare`) and
  `agent/PhoneBox.Agent/ChargeGuard.cs`; `BatteryReminder.swift` ← `www/battery-reminder.js`; `Dictation.swift` ←
  `www/widgets/dictate.js` and `agent/PhoneBox.Agent/Dictation.cs`; `PhoneHaptics.swift` ← `MainActivity.kt`
  (`haptic`, `buzz`)) and `Tools/fake-agent/phone_sim.py` ← `Dictation.cs`, `Program.cs`
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Web/WebFeed.swift` ← `widgets/helpers.js` (`cached`, `every`, `fresh`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Web/Weather.swift` ← `main.js` (`WX`, `wxIcon`, `wxText`, `wxDeg`,
  `loadWeather`, `wxLines`) and `widgets/basic.js` (`W.weather`, `W.forecast`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Web/Sky.swift` ← `widgets/sky.js` (`moonPhase`, `moonLitPath`, `W.sun`,
  `AQI_BANDS`, `W.air`, `W.moon`) and `main.js` (`fmtDur`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Web/Markets.swift` ← `widgets/web.js` (`W.hackernews`, `W.exchange`,
  `W.crypto`, `W.image`) and `widgets/helpers.js` (`fmtNum`, `lines`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Web/AgentWebData.swift` ← `widgets/web.js` (`W.feeds`, `W.stocks`,
  `W.guba`) and `agent/PhoneBox.Agent/Program.cs`, `FeedMonitor.cs`, `Stocks.cs`, `GubaFeed.cs` (their answers)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Web/CustomHTML.swift` ← `widgets/pc.js` (`HTML_PRELUDE` (the page's
  `window.phonebox`), `HTML_KINDS`, `VALUE_GAP`, `httpUrl`, `webFrame`, `W.html`)
- `App/Resources/Localizable.xcstrings` and `InfoPlist.xcstrings` (S18): translations of texts the PhoneBox panel has
  too are taken from `android/app/src/main/assets/www/i18n.js` and `locale-*.js` (STRINGS, PANEL and CATALOG); the
  language list and the `display.language` rules (`Kit/Localization/Localization.swift`) ← `www/i18n.js` (LANGUAGES)
  and `agent/PhoneBox.Agent/Config.cs` (`DisplayConfig.Languages`)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Trackpad/TrackpadEngine.swift` ← `android/app/src/main/assets/www/widgets/controls.js`
  (`W.trackpad`: pointer gain curve, tap, hold and double-tap drag, two-finger scroll with axis lock and coasting, scroll
  bar, multi-finger swipe, spread and pinch, haptic kinds)
- `Packages/DeskPanelKit/Sources/DeskPanelKit/Trackpad/TrackpadHaptics.swift` ← `android/app/src/main/assets/www/widgets/controls.js`
  (`W.trackpad`: `patterns`, `feel`) and `www/main.js` (`buzz`)

The protocol fixtures under `Packages/DeskPanelKit/Tests/DeskPanelKitTests/Fixtures/stock-0.10.19` (including its `state/`, `sse/`, `config/`, `deck/`, `media/`, `edits/`, `phone/`, `web/` and `trackpad/` folders) were recorded from an unmodified PhoneBox agent 0.10.19 release (tokens, names and addresses replaced).

```
MIT License

Copyright (c) 2026 Ersin KOÇ

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
