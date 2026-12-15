# Agent compatibility

This project is a client only. It talks to the stock PhoneBox desktop agent
([ersinkoc/phonebox](https://github.com/ersinkoc/phonebox), MIT) and never ships or patches it. This page records
which agent releases exist, what changed between them that a phone client can notice, the protocol surface a
native client needs, and which agent versions this project claims to support.

## Source read

| | |
|---|---|
| Upstream checkout | `ersinkoc/phonebox` `main` at **`93f0f1f2`** ("Scoop and winget manifests for 0.10.19") |
| Same agent code as | tag **`v0.10.19`** (`e383cd46`); `git diff v0.10.19 93f0f1f -- agent/` is empty |
| Read on | 2026-12-07 |
| Release notes | `gh release list -R ersinkoc/phonebox`; the GitHub release bodies match the `CHANGELOG.md` sections |

Citations use paths relative to the upstream root at that commit, with these abbreviations:
`A/` = `agent/PhoneBox.Agent/`, `www/` = `android/app/src/main/assets/www/`,
`kt/` = `android/app/src/main/java/net/oxog/phonebox/deskpanel/`; other paths, such as `ios/PhoneBox/…`, are
unabbreviated.

## Releases

The agent ships often: seven releases between 2026-12-05 and 2026-12-07. Release assets per OS (v0.10.19):
Windows `PhoneBox-<v>-win-x64-setup.exe` or `PhoneBoxAgent-<v>-win-{x64,arm64}.zip` (also Scoop and winget);
macOS `PhoneBox-<v>-osx-{arm64,x64}.dmg` (menu bar app) or `PhoneBoxAgent-<v>-osx-{arm64,x64}.zip`; Linux
`PhoneBoxAgent-<v>-linux-{x64,arm64}.zip` (glibc). There is no iOS asset; the upstream iOS shell is source-only.
`setup.ps1` and `setup.sh` install the latest release and verify `SHA256SUMS-<v>.txt`.

| Tag | Commit | Published (UTC) | What a phone client notices |
|---|---|---|---|
| v0.10.13 (research reference) | `f4d23220` | 2026-12-05 13:28 | New `POST /api/widget/{page}/{widget}/checklist` (phone-side checklist edits, version-checked, 409 on conflict); new `GET /api/octoprint` and `octoprint` widget; `POST /api/discord/watch?guilds=`; Mistral Vibe sessions and Ollama Cloud quotas appear as new provider ids in existing payloads |
| v0.10.14 | `506fa6ea` | 2026-12-07 09:37 | Largest release. New routes `GET /api/controls/spotify/library`, `GET /api/websites`, `GET /api/sound/{kind}`, `POST /api/media/select?step=` (Windows only), `POST /api/media/volume`, `GET /api/discord/sounds`, `POST /api/discord/sound`, Copilot permission bridge. `GET /api/wallpaper` gains `?page=`; `POST /api/dictate` gains `key`/`mods`. `MediaSnapshot` gains `players`, `playerIndex`; `state.pc` gains per-core CPU and swap fields. Widgets `pet`, `websites`, `equalizer` (Linux), `spotify-library` (155 total). Config gains per-phone `idleDimMin`, `pixelShift`, page `blur`/`source`, appearance `noShadows`/`widgetFill` |
| v0.10.15 | `fb65173c` | 2026-12-07 17:19 | `GET /api/camera` gains `?screen=` (Windows screen as a camera feed); Linux Now Playing volume becomes per app on the same route |
| v0.10.16 | `6e2dd0d4` | 2026-12-07 19:02 | `POST /api/goto/{page}` gains `?device=`; a targeted `goto` event carries `devices[]` and is delivered **only to a stream whose `X-PhoneBox-Device` header matches** (`A/PushStore.cs:17-25`). macOS Now Playing moves to a persistent helper |
| v0.10.17 | `5eaaa09b` | 2026-12-07 19:58 | `phoneapps` widget option "Apps to show" (Android-only widget); no protocol change |
| v0.10.18 | `cf34a2d6` | 2026-12-07 21:24 | `GET /api/procs?top=` may return more than `top` groups (adds the highest-RAM groups); clients must not assume CPU order or a fixed count |
| v0.10.19 (latest) | `e383cd46` | 2026-12-07 23:54 | Linux art fixes, Codex chime timing; no route or shape change |

Across v0.10.13 → v0.10.19 every change is additive: no route was removed, no field was renamed, and the files that
carry pairing, TLS, auth, the event stream and the iOS USB bridge (`Pairing.cs`, `BridgeApi.cs`, `BridgeStream.cs`,
`IosUsbBridge.cs`, `AgentEndpoint.cs`) and `templates.json` are byte-identical between v0.10.12 and v0.10.19. A
client that ignores unknown JSON fields and treats 403/404 as "feature not available" works across the range.

Earlier milestones that a native client depends on (first tag found with `git log -S` and `git tag --contains`):

| Capability | First commit | First tag |
|---|---|---|
| Wi-Fi/Tailscale HTTPS listener, self-signed cert, SHA-256 pin, Bearer token | `b0e288fc` | v0.6.0 |
| `GET /api/stream` (SSE), `X-PhoneBox-Device` and per-phone pages | `6ec145c3`, `fb70a85b` | v0.6.3 |
| Custom HTML widget, automation rules, Linux/macOS agent | `bd5e9508`, `a628a497`, `40ba35bd` | v0.6.3 |
| Smart Stack | `5d66708b` | v0.7.0 |
| Control Deck | `737f58dc` | v0.8.0 |
| Computers widget (`pcswitch`) | `a9437869` | v0.9.6 |
| QR one-time-code pairing, `POST /api/pair/claim` | `ca1f4ccd` | v0.9.8 |
| `GET /api/wake/macs`, `macs` in the claim answer | `abf587a7` | v0.9.25 |
| iOS USB bridge over usbmuxd; `X-PhoneBox-Platform: ios` | `f2292808`, `bf33658c` | v0.9.30 |
| iOS USB bridge runs only while the Wi-Fi listener is active | `21f8ff20` | v0.9.31 |
| usbmuxd relay stays quiet when no socket exists | `36eeb5e4` | v0.10.0 |
| Targeted `goto` (`devices[]`) | `bdb399b8` | v0.10.16 |

## Supported agent versions

| Claim | Versions | Meaning |
|---|---|---|
| **Supported** | **v0.10.13 – v0.10.19** | Source-reviewed for this page. Runtime testing (Linux x64): v0.10.19 for each area with agent routes (fixtures recorded and the four stock-agent tests), and v0.10.13 with the four stock-agent tests (see [verification.md](verification.md)). v0.10.14 – v0.10.18 are claimed from this source review only. Bugs against these versions are ours to fix |
| Expected to work | v0.10.0 – v0.10.12 | Same pairing, TLS, auth, SSE framing and USB bridge as v0.10.19. Widgets and routes added later are missing and must show as unavailable, not as errors |
| Unsupported | < v0.10.0 | Technical floors: v0.9.8 for Wi-Fi and Tailscale (first tag with `POST /api/pair/claim`), v0.9.30 for the USB cable (first tag with the iOS USB bridge). Agents older than v0.9.8 cannot pair an iPhone, because their only pairing route is adb over USB |

Rules that follow from this:

- The agent exposes **no version to the phone**. `GET /api/info` has the version but is local-only
  (`A/Program.cs:612-628`, not in `A/Lan.cs:147-182`), and `state.update.latest` only names an available update.
  Gate features on the presence of `/api/config` entries, `state` fields and 403/404/501 answers, never on a
  version string.
- Re-run the compatibility check for every new upstream `0.10.x` tag: `git diff <last-verified> <new> --stat --
  agent/`, then the route list in `A/Program.cs` and `A/Lan.cs:147-182`, the records in `A/Models.cs` and
  `A/SystemMonitor.cs`, `A/widgets.json` and `A/templates.json`. Add the tag to the tested range when nothing a
  client sees broke.
- Targeted page switches need v0.10.16 and `X-PhoneBox-Device` on the stream request.

## Protocol surface for a native client

### Listeners and transports

| Listener | Address | TLS | Use |
|---|---|---|---|
| Settings / local | `http://127.0.0.1:8765` | none | Desktop settings page and hooks. **Not reachable from the phone** (`A/AgentEndpoint.cs:4-17`, `A/RequestGate.cs:98-107`) |
| Android USB tunnel | loopback random port via `adb reverse tcp:8765` | yes | Android only (`A/UsbLink.cs`, `A/AdbReverse.cs`). Not usable from iOS |
| **Wi-Fi / Tailscale** | `0.0.0.0:<lan.port>`, default **8766** | self-signed, pinned | All iOS traffic, including USB (`A/Program.cs:73`, `A/Config.cs:481-482`) |

- Wi-Fi is **off by default** (`lan.enabled=false`, `A/Config.cs:481`); turning it on needs an agent restart.
  The iOS USB bridge only runs while the Wi-Fi listener is active (`A/IosUsbBridge.cs:86,105-106`), so Wi-Fi must
  be on even for a cable-only iPhone.
- **iOS over USB** (`A/IosUsbBridge.cs`): the agent, not the phone, opens the connection. Through usbmuxd
  (`/var/run/usbmuxd`, `/run/usbmuxd`, or `127.0.0.1:27015` on Windows) it connects into **port 8765 on the
  iPhone** and keeps a pool of 12 pipes. On each pipe the phone writes `PhoneBox-USB 1 <64-hex nonce>\n`, the agent
  answers `AUTH <hex HMAC-SHA256(key=token, msg=lowercase nonce)>\n`, and the phone writes `GO\n` when it wants to
  use the pipe (`A/IosUsbBridge.cs:168-173,334-366`). After `GO` the agent copies bytes to its own Wi-Fi listener,
  so the phone runs a normal TLS session (same pin, same Bearer token) through the pipe. The agent logs the request
  as Wi-Fi. The app must listen on `127.0.0.1:8765` and stay in the foreground. The upstream iOS shell implements
  this in `ios/PhoneBox/PhoneBox/USB/USBLink.swift` and `ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/USBHandshake.swift`.
- Kestrel caps the request line at 16 KB because panel commands carry their arguments in the query string
  (`A/Program.cs:66-68`).

### Pairing

The desktop settings page (Settings › General › Wi-Fi & Tailscale › Pair a phone over Wi-Fi) shows a QR code with
this link (`A/Pairing.cs:83-89`); everything is in the fragment so the web host never sees it:

```text
https://ersinkoc.github.io/phonebox/pair/#v=1&pc=DESKTOP-1&fp=<64 lowercase hex>&port=8766&h=192.168.1.10,100.101.102.103&c=<22-char base64url code>
```

| Field | Meaning |
|---|---|
| `v` | `1` |
| `pc` | computer name, URI-escaped |
| `fp` | SHA-256 of the certificate DER, lowercase hex |
| `port` | Wi-Fi listener port |
| `h` | private IPv4 (10/8, 172.16/12, 192.168/16) then Tailscale 100.64/10 addresses (`A/Lan.cs:99-132`) |
| `c` | one-time code: 16 random bytes, base64url, 5 minutes, single use, dropped after 10 wrong tries (`A/Pairing.cs:15-62`) |

The pairing web page also offers an "Open in PhoneBox" button that opens `phonebox://pair?v=1&...` with the same
fields in the query. The agent never generates that form; both upstream apps parse it
(`ios/PhoneBox/PhoneBoxKit/Sources/PhoneBoxKit/PairLink.swift:6-75`). This project should register its **own** URL
scheme and accept the `https://ersinkoc.github.io/phonebox/pair/#…` link by paste and QR scan; it cannot claim that
domain as a universal link.

The phone confirms the computer name and the check code (first 8 hex digits of `fp`, upper case, `A1B2 C3D4`,
`A/Pairing.cs:95-96`), connects to one of `h` with the certificate pinned to `fp`, and claims the code:

```http
POST /api/pair/claim HTTP/1.1
Content-Type: application/json
X-PhoneBox-Model: iOS 18.2 iPhone

{"code":"Zq3Lw0…"}
```

```json
{"enabled":true,"pc":"DESKTOP-1","port":8766,"token":"<43-char base64url>","fingerprint":"<64 hex>",
 "hosts":["192.168.1.10","100.101.102.103"],"macs":["AA:BB:CC:DD:EE:FF"]}
```

Any failure is a bare **403** (`A/Program.cs:1880-1899`). The client must compare the answer's `fingerprint` with the
link's before storing the token.

### Authentication and headers

- **Certificate pinning**: ECDSA P-256, self-signed, no SAN, valid 20 years (`A/Lan.cs:17-39`). Accept the
  connection only when SHA-256 of the leaf certificate DER equals the stored `fp`; there is no hostname to verify
  and no fallback to the system trust store.
- **Token**: one shared `lan.token` for every Wi-Fi phone (`A/Lan.cs:134-140`). There is no per-phone token, no
  device approval and no per-phone revocation; "New key (unpair phones)" on the desktop unpairs every phone at once.
  Forgetting a computer on the phone only deletes local data.
- Requests carrying an `Origin` header are refused on the phone listeners (`A/Lan.cs:210`). A native client must
  not send one.

| Header | Send | Why |
|---|---|---|
| `Authorization: Bearer <token>` | always | The only authentication |
| `X-PhoneBox-App: <client version>` | always | Marks a phone as present; the agent routes AI permission prompts to the phone only while one was seen recently (`A/RequestGate.cs:109-112`, `A/ApprovalStore.cs:44-46`) |
| `X-PhoneBox-Platform: ios` | always | Suppresses Android update fields and APK logic (`A/RequestGate.cs:25-40,120-123`) |
| `X-PhoneBox-Device: <≤32 alnum>` | always, **including `/api/stream`** | Phone identity: per-phone pages, home page and display settings, targeted `goto`, per-widget permission scope (`A/PhoneRegistry.cs:19-21`, `A/Config.cs:115-131`) |
| `X-PhoneBox-Model: <printable ASCII ≤40>` | always | Name in Settings › Phones; an `iOS`/`iPhone`/`iPad` prefix also marks the client as iOS (`A/RequestGate.cs:30-37`) |

The device id must be stable per install. The upstream iOS shell uses 12 random lowercase hex characters in
`UserDefaults` (`ios/PhoneBox/PhoneBox/Networking/DeviceIdentity.swift`); this project should keep its own id per install
and send the same id to every paired computer.

### Reading state: stream first, polling as fallback

| Mechanism | Detail |
|---|---|
| `GET /api/stream` | Server-Sent Events over the pinned TLS session (`A/Program.cs:1142-1226`). Frames are `event: <name>\ndata: <one-line JSON>\n\n`, with no `id:` lines. Events: `state` (the full state object, every whole second and within 100 ms of a volume or media change), `event` (one `PanelEvent`, sent immediately), `work` (coding-session feed, every 2 s when it changed), `spectrum` (`{"b":[48 numbers]}` while the analyzer runs). The 1 s `state` frame is the heartbeat; there are no comment pings. iOS clients get their own frame cache without Android update data |
| `GET /api/state?ev=<seq>` | Same `state` object plus `events` newer than `seq` (at most one minute old, `A/PushStore.cs:204`). The panel polls it every 1 s whenever the stream is not live and backs off to 2/4/8/10 s on failure (`www/main.js:4235-4250`). After an agent restart `evSeq` drops: arm a `?ev=0` replay and keep polling for it **even while a new stream is live**, because a stream only sends events emitted after it connected, so events the restarted agent queued before the reconnect arrive only through this poll. Keep the replay armed when the request fails, when its answer is stale (another restart armed a newer replay meanwhile), or when the answer's `evSeq` ends below the highest sequence number that overflowed out of the client's event buffer; disarm it only once an applied answer to that replay covers those dropped sequence numbers (`A/Program.cs:1170-1171`, `www/main.js:4238-4248`) |
| `GET /api/config` | `{version, config}`: pages, widgets with options, shortcuts (labels only, never commands), rules (`id,name,enabled,when,then`), display, night, weather, bridge, Home Assistant URL, MQTT actions (`A/Config.cs:146-209`). Reload when `state.cfgVersion` changes and every 60 s |
| `GET /api/push` | Webhook values `{version, items}`; reload when `state.pushVersion` changes |
| Per-feature reads | `/api/approvals` (5 s), `/api/work` (3 s without stream), `/api/quotas` (30 s), `/api/calendar` (2 min), `/api/media` (5 s while Now Playing is visible), `/api/procs` (2 s while shown), `/api/controls/state` (per Control Deck widget), `/api/controls/levels` (100 ms while a meter is visible) |

Display settings (S13) are read from this device's `/api/config`: `config.display` (theme, accent, appearance,
wallpaper look, `standby`, `standbyGraceSec`, `nightWhenUnreachable`, `unreachableNightDelayMin`, `proximityWake`,
`pixelShift`, `idleDimMin`, `eInk`, `orientation`, `pin`, `volumeKeys`; the per-phone `idleDimMin` and `pixelShift`
overrides are already applied by the agent), `config.night`, `config.wallpaperRev`, `pages[].appearance`,
`pages[].photoBg` with `pictureRev`, and the rules' `then: "night"`. Pictures come from `GET /api/wallpaper?v=<rev>`
(`&page=<id>` for a page's own picture) and the Photo frame's `GET /api/photos` and `GET /api/photos/{id}`, over the
pinned session like every other read. **Standby against a stock agent:** the agent sends the saved `standby` only on
its adb USB listener to the Android phone it drives, and `"off"` to every other client (`A/Program.cs:1402-1410`,
`A/Config.cs:153,385-396`); this client is never that phone (its cable relay reaches the Wi-Fi listener), so with a
stock 0.10.19 agent it always holds the screen. The release path is implemented and covered by unit tests and the
fake agent for an agent that sends `data` or `power`.

`URLSession.bytes(for:)` with the pinning delegate reads the stream on iOS 15+. On iOS the stream lives only while
the app is in the foreground; reconnect on `scenePhase == .active` and fall back to polling while reconnecting.

`state` top-level keys (`A/Program.cs:732-761`): `update, ts, host, os, cfgVersion, pushVersion, evSeq, events, pc,
media, audio, mediaAudio, ping, rules, rulesPaused, privacy, obs, toggles, cycles, phoneMic`. Trimmed example:

```json
{"ts":1765100000000,"host":"DESKTOP-1","os":"windows","cfgVersion":"638…","pushVersion":3,"evSeq":42,"events":[],
 "pc":{"cpu":12.5,"cpuTemp":48,"ramUsedGb":14.2,"ramTotalGb":32,"gpus":[{"name":"RTX 4070","util":3,"temp":40}],
       "netDownBps":12000,"netUpBps":3000,"disks":[{"name":"C:","usedGb":400,"totalGb":1000}],"uptimeSec":86400},
 "media":{"app":"Spotify","title":"Song","artist":"Artist","playing":true,"posMs":61000,"durMs":200000,"artId":7,
          "canSeek":true,"players":1,"playerIndex":0},
 "audio":{"volume":40,"muted":false,"canControl":true},
 "ping":{"host":"1.1.1.1","ms":12,"lossPct":0},"rules":[],"rulesPaused":null,
 "privacy":{"mic":false,"camera":false},"obs":null,"toggles":{"mute":false},"cycles":null,"phoneMic":null}
```

`PanelEvent` kinds (`A/PushStore.cs:9`): `notify` (`{title,text,level,wake,sound,page?,vibrate?}`), `goto`
(`{page,rule?,name,detail,priority,countdown,hold,devices?}` or `{step:"next"|"prev"}`), `back` (`{rule}`), `refresh`,
`reload`, `approval`, `approval-done`, `push`.

Since 0.11.1 a Linux agent can mirror the computer's own desktop notifications (opt-in, `A/Unix/ComputerNotifications.cs`)
as `notify` with `source: "computer"`, `app` and `key`, and a burst summary with `more` (the held count; the phone says
"{n} more from {app}" in its own language). The agent promises they are shown for the session and never stored on the
phone (PRIVACY.md): the app lists them in the inbox in memory only, up to 30 apart from the stored 30, like the panel
(`www/main.js` handleNotify, `note.transient`).

### Commands

Panel commands are `POST` with arguments in the query string and an empty body (`A/Program.cs:66-68`). JSON bodies
exist only for the pairing claim, trackpad POSTs, and the macOS phone bridge. **Never retry a POST** after the request
may have reached the agent: a repeated shortcut or power action is worse than a failed one. Both upstream apps retry
only when the connection was never established (`ios/PhoneBox/PhoneBox/Networking/AgentClient.swift:100-109`).

| Action | Request | Answer |
|---|---|---|
| Run a shortcut | `POST /api/run/terminal` · long press `?hold=true` · value key `?value=37` | 200 empty; 400 `{"error":…}`; 429 when more than a few per second |
| Control Deck | `POST /api/controls/command/session?id=application:spotify&value=40` · `…/command/ptt?op=begin&id=<mic>` → lease, then `?op=renew&lease=<lease>` every second, `?op=end&lease=<lease>` | `{"ok":true,"error":null,"lease":null}` |
| Media | `POST /api/media/playpause` · `POST /api/media/seek?ms=61000` · `POST /api/media/select?step=1` | `{"ok":true,"media":{…}}` |
| Volume | `POST /api/volume?level=40` · `?op=mute\|up\|down` | `{"volume":40,"muted":false,"canControl":true}` |
| Trackpad | WebSocket `GET /api/trackpad` (Bearer) with text frames, or `POST /api/trackpad` with a JSON body; `{"type":"move","dx":12,"dy":-3}`, types `move, click, rightclick, down, up, scroll, hscroll, swipe3up…swipe4right, spread, pinch` (gestures act only on macOS) | WebSocket: 101 Switching Protocols, then no replies. POST: send a JSON body with a known `Content-Length` (the agent ignores a body without one), answer 200 empty. Other methods 405. Both answer 403 unless a `trackpad` widget with `control: true` is on an enabled page (`A/TrackpadHandler.cs:16-17,165-213`) |
| AI permission prompt | `GET /api/approvals` → `{items, now}`; `POST /api/approvals/{id}?decision=allow\|deny\|always&value=` | |
| Rules | `POST /api/rules/pause?minutes=60` (0 resumes) | `{"pausedUntil":…}` |
| Note edit | `POST /api/widget/<page>/<widget>/note?text=…&version=<cfgVersion>` | `{"version":"…"}` or 409 |
| Checklist edit | `POST /api/widget/<page>/<widget>/checklist?op=add&text=Milk&version=<cfgVersion>` · `?op=rename&index=2&expect=Old&text=New&version=…` · `?op=remove&index=2&expect=Old&version=…` (`A/Program.cs:587-600`, `A/ChecklistEdit.cs:53-90`) | `{"version":"…","items":[…]}`; 409 when the version or the item at `index` no longer matches `expect`; 400 `{"error"}`; 404 |
| Phone clipboard → Mac | `POST /api/bridge/clipboard` with `{"text":"hello"}` | `{"ok":true}`; 403 switch off; 501 agent not on macOS |
| Phone battery report | `POST /api/phone/battery?level=80&plugged=true&viewWidth=…&viewHeight=…` every 30 s | 200, empty; 400 without a whole-number `level` or a `true`/`false` `plugged`. Feeds the agent's charge guard (`GET /api/charge` on the settings port shows `phone.level`, `plugged`) and the editor's preview size. iOS sends no `temp`, `source` or `usb` (EX-11); checked against stock 0.10.19 (`Fixtures/stock-0.10.19/phone/`) |
| Dictation | `POST /api/dictate?widget=<page>/<widget>&text=…` · `?widget=…&key=left&mods=ctrl,shift` (keys `enter backspace esc tab up down left right`, mods `ctrl alt shift`; text ≤ 1000 characters, query only, no body; the phone waits 30 s) | `{"ok":true}`; 403 `{"error":"typing is off: …"}` unless that widget has `control: true` on a page of this phone; 400 nothing to type or an unknown key; 409 Windows administrator window; 413 too long; 429 still typing (`A/Dictation.cs`) |
| Wake-on-LAN MACs | `GET /api/wake/macs` | `{"macs":["AA:BB:CC:DD:EE:FF"]}` (the claim carries the same list); the phone keeps its stored list when the answer has no usable entry |

Many widget routes also check that a widget of the matching type, often with `control: true`, sits on a page
enabled for this phone, and answer 403/404 otherwise. Per-widget calls carry `widget=<pageId>/<widgetId>` (inside a
Smart Stack `<pageId>/<stackId>:<cardId>`, `A/PanelWidgets.cs:5-16`). The full route table, grouped by feature, is
in [feature-matrix.md](feature-matrix.md); the allow-list of phone-reachable paths is `Lan.AllowedOverLan`
(`A/Lan.cs:147-182`).

### Things this client does not use

- `GET /api/pair`, `GET /api/proxy`, `GET /api/app/apk`, `/api/phone-mic*`, `/api/adb/wifi/*`: Android USB, APK
  update, phone microphone over adb, wireless adb. `/api/app/apk` answers 404 to iOS.
- `X-PhoneBox-Panel` and `X-PhoneBox-Timeout`: the upstream WebView shells read them; the agent ignores them.
- `GET/PUT /api/settings`, `/api/catalog`, `/api/info`, `/api/phones`: local-only. Layouts are edited on the
  desktop; the phone only reads them.
