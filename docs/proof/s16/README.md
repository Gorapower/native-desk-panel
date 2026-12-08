# S16 proof: phone extras

Dictation, the battery report and battery care, the battery reminder, haptics and Wake-on-LAN, each per host.

## Unit tests (`Packages/DeskPanelKit/Tests/DeskPanelKitTests/PhoneTests.swift`)

`swift test` on macOS: 572 tests, 4 skipped (the stock-agent tests), 0 failures; the same suite passes on the iPhone 17
simulator (`sim-test`), and the app-hosted tests pass (`app-test`, the widget registry contract).

- **Wake-on-LAN**: the 102-byte packet; the three MAC forms and the refused ones; reported lists cleaned, deduplicated,
  at most 4, an empty answer keeps the stored list; the stock claim's `macs` reach the credentials; records stored
  before `macs` decode; only links whose subnet holds a paired or found address (never a typed one, a name or a
  Tailscale address); subnet broadcasts for /24, /22, /16 and none for /31; three rounds where one failure never
  skips the rest; broadcasts refused with `EHOSTUNREACH` reported as "blocked" (INV-3); a cancelled pause ends the
  burst; the 10 s cooldown and 3 minute window; two hosts each wake only their own MAC; nothing sent without MACs or
  off the computer's network.
- **Battery report**: due 5 s after start and every 30 s after (5, 35, 65, 95 s); nothing while the host does not
  answer or iOS has no level, and a report due while connecting goes out once the host answers; the panel size
  brings it forward and rides along; the MACs refresh at most once a minute and are stored only when changed; the
  registry keeps a host's MACs when it is paired again without them and stores refreshed ones in that host's item.
- **Battery care and reminders**: `config.charge` from the stock config and defaults; tones and the care line; the
  reminder's unplug and plug events on the computer's cable, none over Wi-Fi only or with the guard on, snooze,
  mute until the next cable session, hidden behind the night screen, auto-dismiss after 3 s, state that survives a
  relaunch, new limits start a new event.
- **Haptics**: iPad hardware (`supportsHaptics` false) plays nothing for taps or patterns; iPhone plays them, except
  at night or with `display.vibrate` off.
- **Dictation** (scripted recognizer, recording sender): options; request paths (encoding, modifier order, too-long
  text refused whole); speech sent once to the widget's host with the language and on-device option; a late event
  of a finished session ignored; the agent's refusal shown, no answer not retried; typing off sends nothing; leaving
  the screen cancels the recognizer; recognizer failures and no speech; a key after a text goes out after it, with
  the modifiers released; new options from the computer close the microphone but keep the send guard and the order of
  requests already on their way.

## Stock agent 0.10.19 (Linux x64 release, isolated, `StockPhoneIntegrationTests`)

```
STOCK-PHONE battery=/api/phone/battery?level=63&plugged=true&viewWidth=852&viewHeight=393 claim-macs=1 wake-macs=1
  dictate=typing is off: turn on "Type the text on the computer" in the dictation widget's settings
$ curl -s http://127.0.0.1:18765/api/charge
{"phone":{"level":63,"plugged":true,"temp":null,"at":1796748982819,"source":null,"usb":null},"power":null,...}
```

The charge guard holds the phone's report (`Fixtures/stock-0.10.19/phone/`, MAC replaced). No smart plug or shortcut
was configured, so no power was switched; nothing was typed and no wake packet was sent to a real machine.

## Simulators (fake agent, `--config synthetic/config/phone.json`)

The fake agent logged the battery reports (`level=84&plugged=true&viewWidth=402&viewHeight=724` from the iPhone,
`level=38&plugged=false&viewWidth=853&viewHeight=660` from the iPad; the Simulator battery is set with
`NDPSimulatedBattery`), the text typed from the field (`{"widget":"phone/type","text":"Hello from the phone","enter":true}`)
and keys from both devices (`left` with `ctrl,shift` on the iPhone, `tab` on the iPad). With the agent silent the
**Wake** button appears; the iPhone's tap sent magic packets that a UDP listener on the Mac received
([wake-listener.txt](wake-listener.txt): six 102-byte packets for the fixture MAC `02:00:00:00:00:01`, three rounds to
255.255.255.255 and 192.168.50.255; the direct copy went to the fake agent's machine). The Simulator uses the Mac's
network stack, so this does not show iOS's entitlement check (INV-3).

| iPhone 17, iOS 27.2 | | |
| --- | --- | --- |
| ![](iphone-1-portrait.png) | ![](iphone-3-portrait-small-sizes.png) | ![](iphone-5-offline-wake-sent.png) |
| Phone page | Small sizes | Offline, wake sent (keyboard up) |

| iPhone landscape | Small sizes; a two-row Dictation widget gets the one-line key row |
| --- | --- |
| ![](iphone-2-landscape.png) | ![](iphone-4-landscape-short-keypad.png) |

| iPad mini (A17 Pro), iOS 27.0 | | |
| --- | --- | --- |
| ![](ipad-1-portrait.png) | ![](ipad-2-landscape.png) | ![](ipad-3-portrait-offline-wake.png) |
| Portrait | Landscape with the sidebar | Offline: Wake button |

`iphone-1` to `iphone-4` come from the build after review round 2; `iphone-5` (the wake) from the first build, the iPad
ones from the build after round 1 (same layouts at those sizes).

## Pending (physical device)

The microphone and speech recognition prompts and recognition itself (no microphone was opened in the Simulator,
which would use the Mac's); a real battery level and charging state; haptics on an iPhone; Wake-on-LAN from a device
(broadcast refused without Apple's multicast entitlement, the direct packet, a real sleeping computer); the battery
reminder with a real USB cable session.
