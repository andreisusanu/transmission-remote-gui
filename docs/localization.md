# Language packs

Select **Settings → General → Language → 简体中文** for Simplified Chinese or
**Français** for French. The
choice is saved under the existing `appLanguage` preference and takes effect
immediately, including native table headers. **System** uses the first supported
macOS language preference, or English if none is supported. Simplified Chinese
matches `zh-Hans` / `zh-CN` / `zh-SG`; Traditional Chinese does not silently select
the Simplified Chinese pack. French matches any `fr` region (`fr-FR`, `fr-CA`, …).

## Structure

`Sources/TransmissionLocalization/` is a small Foundation/Observation-only module:

- `LanguagePack.swift`: native display name, formatting locale, matching language
  codes, UI strings and a separate torrent-status vocabulary.
- `English.swift`: English is the source language, so this holds only the few keys
  with a context suffix (see below).
- `Hungarian.swift`: Hungarian strings and statuses.
- `SimplifiedChinese.swift`: independently written Simplified Chinese strings;
  familiar BitTorrent terminology follows the classic transgui UI where useful.
- `French.swift`: French strings and statuses.
- `Localization.swift`: language registration, preference persistence, observable
  runtime switching and common fallback/formatting behavior.

The app's existing `loc`, `locStatus` and `locError` entry points remain in place.
The RPC library and daemon operations do not depend on the localization module.
Arbitrary torrent names, labels and tracker error messages are never translated;
only the known tracker `Success` result is localized.

## Adding another language

1. Add a file with a `LanguagePack`, using the English source text as keys. Provide
   a native language name, a formatting locale and supported language codes.
2. Add an `AppLanguage` case and map it to that pack in `AppLanguage.pack`. Do not
   rename existing raw values: they are saved preferences.
3. Add its BCP-47 code to `CFBundleLocalizations` in `Scripts/build-app.sh`. This
   lets macOS recognize the supported language for standard system UI.
4. Add language-resolution and translation tests, and update the documented list
   of languages. No SwiftUI/RPC changes are needed for an ordinary new pack.

UI keys are the English text itself, so a missing translation shows up in English.
When one English word needs different translations in different places, give the key
a context suffix and add the plain text to `English.swift`: `"Open (port)": "Open"`
is the state of a port, `"Open"` the button. Torrent statuses have their own table,
so a status can be translated differently from a label with the same text.
Verification progress is preserved exactly; weekday labels use the selected pack's
formatting locale.

Run `swift run LocalizationTests` and `swift run KitTests`, and build the app with
`swift build -c release --product TransmissionRemoteGUI`. The localization runner
checks every key and static `loc()` call for nonempty Hungarian, Chinese and French
coverage, the English context suffixes, fallback, system language/script matching,
saved-preference compatibility, runtime observation, all torrent statuses, verification percentages, weekdays,
notification strings and tracker diagnostics. It uses isolated UserDefaults,
needs no daemon, and runs in CI.
