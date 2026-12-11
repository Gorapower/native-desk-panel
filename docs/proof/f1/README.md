# F-1 to F-3: the phase 1 gate's open gaps, closed

Date 2026-12-11, branch `t3/close-phase-one-gaps` on `main` `8a08077`. Gaps as listed in
[../../phase-1-handoff.md](../../phase-1-handoff.md#closed-after-the-review-2026-12-11).

## Tests

From the repository root, staged on the Mac's `/Volumes/Work` (`Tools/mac-remote.sh`):

| Run | Result |
| --- | --- |
| `kit-test` | 663 run, 4 skipped (the stock-agent tests), 0 failures |
| `sim-test` (iPhone 17, iOS 27.2) | 658 passed, 4 skipped, 0 failed |
| `app-test` | 11 passed |
| `build` | green |
| `Tools/l10n/l10n.py check` | 1375 texts, 0 problems (no new text) |

New tests, one per gap:

| Gap | Test |
| --- | --- |
| F-1 | `WeatherTests.testAODWeatherLineNeedsAODAndAPlace`: a place only in AOD and only with a city and numeric coordinates; never the stock default place when none is set |
| F-2 | `SteamTests.testOwnGameTiles`: shortcut-list order, removed shortcuts skipped, uploaded picture as cover, `POST /api/run/{id}` (never `/api/steam/launch`), the found twin shown once as the own game keeping a favourite's place (by shortcut and by name), shown with "only favorites" and while the library is unread or off, refused without "Let the phone start games" |
| F-3 | `TrackpadHapticsTests`: with `display.vibrate` off, on the night screen or with the widget's haptics off nothing plays; otherwise the stock patterns (`0,14`, `0,14,70,14` …) with only the vibrations scaled; nothing on a device without haptics |

Without the fixes: the three tests were built on a scratch copy (on `/Volumes/Work`, deleted afterwards) with the Kit
sources of `8a08077` (`Steam.swift`, `Weather.swift`, no `TrackpadHaptics.swift`); `swift build --build-tests` fails
on `WeatherPlace` has no member `aod`, `SteamLibraryOptions.Tile` has no member `launchPath` / extra argument
`shortcuts`, `PhoneHaptics` has no member `feel` and `TrackpadFeel` has no member `vibration`.

## Simulators

Fake agent on Linux: `python3 Tools/fake-agent/fake_agent.py --name "Studio PC" --port 28766 --config
synthetic/config/agent-fed.json --reusable-code`. The fixture config now has two shortcuts, `sc-rally` ("Desert Rally",
with an uploaded picture, which the fake agent now draws for `/api/shortcuts/icon?…&upload=true`; the phone adds
`&v=<iconRev>` so a new upload is a new address) and `sc-moonfall`
(no picture: initials), ticked in the Game library's `games`. The library's found game "Desert Rally" names
`sc-rally` as its shortcut, so it is shown once, as the own game. Both simulators paired from an empty pairing
(check code FE4B 4D29), driven through the T3 Device tools only.

**F-2, own-game tiles.** The favourite (Orbit Mechanic) first, then the own games Desert Rally (uploaded picture) and
Moonfall (initials), then the Steam and found games; the count says 9 (5 Steam, 2 found outside Steam, 2 own). On the
iPhone, two taps on Desert Rally ("Tap again to play", then "Starting Desert Rally") sent exactly one request to the
fake agent (fixture-proven; the iPad showed the tiles, no launch was sent from it):

```
"path": "/api/run/sc-rally", "status": 200, "ok": true
```

| iPhone 17 | iPad mini |
| --- | --- |
| ![](iphone-own-games.png) | ![](ipad-own-games.png) |
| ![](iphone-own-games-landscape.png) | ![](ipad-own-games-landscape.png) |

**F-1, AOD weather line.** Overview › **Always On**: the night clock, the date and "-1° Overcast · Tallinn" (the
config's place; live Open-Meteo, read by the phone). AOD turned off again afterwards on both.

| iPhone 17 | iPad mini |
| --- | --- |
| ![](iphone-aod-weather.png) | ![](ipad-aod-weather.png) |
| ![](iphone-aod-weather-landscape.png) | ![](ipad-aod-weather-landscape.png) |

**F-3, trackpad haptics.** Not observable on a Simulator or an iPad (no vibration motor); the gating is the unit test
above. Feeling it on an iPhone is part of V-6.
