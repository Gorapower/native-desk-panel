# Proof record — S18 Localization (2026-12-08)

Build host: Mac mini over SSH, Xcode 27.2, XcodeGen 2.46 from Homebrew. Linux worker without Xcode. Rebased on main at 650b7a8 (S11 included).

The app's own texts in the PhoneBox panel's 24 languages (DS-21): 1,365 catalog keys in
`App/Resources/Localizable.xcstrings` plus 4 permission texts in `InfoPlist.xcstrings`, each in all 23 languages other
than English. 585 keys reuse the PhoneBox panel's own translations where the English text is the same (about 13,100 of the
31,395 translations, `www/i18n.js` and `locale-*.js` at v0.10.19); the rest were translated for this slice, and the
362 the translator was unsure of are listed in [translation-doubts.md](translation-doubts.md) for review.

| Check | Result |
| --- | --- |
| `python3 Tools/l10n/l10n.py check` (Linux) | `1365 texts, 1365 catalog keys, 0 problems` |
| `swift test` (DeskPanelKit, macOS) | 615 run, 4 skipped (stock agent tests without a link), 0 failures. `LocalizationTests`: catalog keys from interpolation (`%@`, `%1$@`, `%%`), reordered placeholders, the host's `display.language` (`pt` → `pt-PT`, `zh` → `zh-Hans`, case, `auto`), lookup in the override language's lproj, Arabic values isolated (U+2068/U+2069), the pseudo-language keeping placeholders, a language change observed by a reader of `L()`, **every key of both catalogs in all 24 languages with the same placeholders**, and the sources covered by the catalog (`l10n.py check`) |
| `xcodebuild test` DeskPanelKit on iPhone 17 / iOS 27.2; app-hosted tests | 610 passed, 4 skipped; 11 passed |
| `xcodebuild build` (app + Share extension) | Succeeds; the app and the extension each carry 24 `.lproj` folders |
| Simulator runs below, T3 Device tools, fake agent on Linux | Language by launch argument (`-AppleLanguages (ar)`), the pseudo-language by `-NDPPseudoLanguage YES -NSDoubleLocalizedStrings YES -NSAccentuateLocalizedStrings YES`, a computer's own language by its config (`synthetic/config/ai-language-de.json`, `…-ar.json`). The simulators' system language was not changed |

| | iPhone 17 / iOS 27.2 | iPad mini (A17 Pro) / iOS 27.0 |
| --- | --- | --- |
| Pseudo-language: hosts list | [iphone-pseudo-hosts](iphone-pseudo-hosts.png) | [ipad-pseudo-hosts](ipad-pseudo-hosts.png) |
| Pseudo-language: dashboard page | [iphone-pseudo-dashboard](iphone-pseudo-dashboard.png) | [ipad-pseudo-dashboard](ipad-pseudo-dashboard.png) |
| Pseudo-language: approval card | [iphone-pseudo-approval](iphone-pseudo-approval.png) | [ipad-pseudo-approval](ipad-pseudo-approval.png) |
| Arabic (RTL): hosts list | [iphone-ar-hosts](iphone-ar-hosts.png) | [ipad-ar-hosts](ipad-ar-hosts.png) |
| Arabic (RTL): dashboard page | [iphone-ar-dashboard](iphone-ar-dashboard.png) | [ipad-ar-dashboard](ipad-ar-dashboard.png) (with the failover banner) |
| Arabic (RTL): approval card | [iphone-ar-approval](iphone-ar-approval.png) | [ipad-ar-approval](ipad-ar-approval.png) (`src/*` kept in order) |
| German from the computer's config (system English) | [dashboard](iphone-de-host-dashboard.png), [approval](iphone-de-host-approval.png) | [approval with sidebar](ipad-de-host-approval.png) |
| Arabic from the computer's config (system English) | [dashboard, RTL](iphone-ar-host-dashboard.png) | |
| The computer's language changed German → Arabic while its panel is open | [still on page 2, redrawn in Arabic](iphone-ar-live-switch.png) (final build) | |

What the pseudo-language shows: every text from the catalog is accented (`L()` texts also bracketed and ~40 % longer,
SwiftUI's literals doubled by iOS); plain English on screen is user content from the computer (widget titles such as
UPTIME, process and device names, the prompt text) or a brand. Truncation at double length appears in narrow places
(the iPad sidebar title, widget headers), as expected; the real languages fit the same places in the Arabic and German
runs.

Review (3 rounds, gpt-6.2-sol) changed: a language change redraws the panel in place (texts observe
`Localization.changes`) instead of rebuilding it, so the page, pause and queue stay; the connection error is kept
untranslated and shown in the window's language; the fallback page keeps "Home" for routing and shows it translated;
dates, weekday names, stock names and header case follow the shown language's locale; Discord channel kinds and the
pet's mood are named in the language. Declined: translating only the built-in fallback page when a computer sends an
identical one, and English casing for computer-typed titles under Turkish (the PhoneBox panel uppercases them with
the panel language too, `main.js` `en()`).

Found on the way and fixed: iOS's own pseudo-language flags eat the `%` of a placeholder (`1$@ on 2$@`), so the
`L()` texts use the app's own pseudo-language; an Arabic sentence reversed a left-to-right value (`*/src`), so values
are isolated in right-to-left languages, as the PhoneBox panel does.

Not localized, on purpose: user content from the computer's config and its agent (names, titles, prompt text, media
and process names), brand names, units (`h`, `m`, `GB`), the English word clock (`Time in words`, it needs its own
rules per language) and the checklist starter items (they are sent back to the agent as `expect`). Dates and numbers
follow the language's formats where SwiftUI formats them; the app's own short formats (`2h 23m`) stay as they were.
