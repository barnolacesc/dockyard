# Translating Dockyard

Dockyard maintains English (en) and Catalan (ca) for both the app and website. Contributions to improve these translations are welcome; new features only require these two languages.

The **app** bundles translations for macOS and Mobile Companion. The **website** (dockyard.barnola.net) has its own translations.

## Translation philosophy

We treat translations as **native copywriting**, not literal word-for-word conversion. Each language should read as if it were written by a native speaker, not run through a machine translator. Adapt idioms, restructure sentences, and adjust tone to feel natural in the target language.

## App translations

The app uses Apple's standard `.strings` format. Each language has its own directory under `Localization/`.

### File structure

```
Localization/
├── en.lproj/
│   ├── Localizable.strings    # macOS interface
│   ├── MobileCompanion.strings # Phone interface
│   └── InfoPlist.strings      # System permission descriptions
└── ca.lproj/
    ├── Localizable.strings
    ├── MobileCompanion.strings
    └── InfoPlist.strings
```

### String format

Strings use Apple's key-value format:

```
/* Section comment */
"Key text" = "Translated text";
```

The key (left side) is always the English string. The value (right side) is the translation. For English, key and value are identical.

### Improving existing translations

1. Open the relevant table under `Localization/<lang>.lproj/`.
2. Find the string you want to improve
3. Change the value (right side) only. Never change the key (left side).
4. Do the same in `InfoPlist.strings` if relevant

### Adding a string

When adding a new user-facing string to the app, it **must** be added to both language files. If you don't speak one of the languages, add the English string as a placeholder and note it in your PR so someone else can translate it.

### Mobile Companion

The phone follows the language selected for Dockyard on the Mac. Add each label to both copies of `MobileCompanion.strings`. Use the English key in `Resources/Web/index.html` and call `localize()` for labels created in `Resources/Web/app.js`. Keep named placeholders such as `{count}` intact. Leave terminal output, project names and saved prompts in their original language.

Run `node --test scripts/test_companion_web.js` to check the web labels and placeholders. The repository's localization checks also verify that both tables are bundled and share the same keys.

## Website translations

The website uses [Hugo](https://gohugo.io/) with two translation mechanisms: **i18n files** for UI strings used in templates, and **content files** for full pages.

### File structure

```
website/
├── hugo.toml                  # Language definitions
├── i18n/
│   ├── en.toml                # Template UI strings (English)
│   └── ca.toml
└── content/
    ├── _index.md              # Homepage (English)
    ├── docs.md                # Docs (English)
    ├── get.md
    ├── legal/privacy.md
    └── ca/                    # Catalan content
        ├── _index.md
        ├── docs.md
        ├── get.md
        └── legal/privacy.md
```

### i18n strings (template UI)

These are short strings used in Hugo templates (navigation, buttons, section headings). Each language has a TOML file in `website/i18n/`:

```toml
[nav_features]
other = "Features"

[hero_download]
other = "Download"
```

### Content pages

Full-page content lives in `website/content/`. English pages are at the root, and translations go in the `ca/` subdirectory. Each translated page must have the same filename as its English counterpart.

### Testing website translations locally

```bash
cd website
hugo server
```

Then visit `http://localhost:1313/` for English, `http://localhost:1313/ca/` for Catalan.

## Known gotchas

### Hugo: do not use `.AllTranslations`

Hugo's `.AllTranslations` function returns duplicates because our localized `contentDir` directories are nested inside the English `content/` directory. Instead, the language switcher uses a hardcoded list:

```go
{{ $codes := slice "en" "ca" }}
```

Keep this list limited to English and Catalan in `docs.html` and `footer.html`.

### App strings use the English text as the key

In `Localizable.strings`, the key is the English string itself. This means if you change the English text, you need to update the key in **both** language files.

### SwiftUI vs AppKit localization

- **SwiftUI** (`Text`, `Button`, `Label`): use string literals directly. SwiftUI treats them as `LocalizedStringKey` automatically.
- **AppKit** (`NSOpenPanel`, `NSAlert`, etc.): use `NSLocalizedString("string", comment: "")`.
- **String interpolation with images**: split into `Text` concatenation, e.g. `Text("Press ") + Text(Image(systemName: "command")) + Text(" N")`.

## Questions?

Open an [issue](https://github.com/barnolacesc/dockyard/issues) or ask in your PR if anything is unclear.
