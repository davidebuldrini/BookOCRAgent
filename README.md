# BookOCR Agent

macOS menu bar app for automatic OCR of multi-column books with page turning.


https://github.com/user-attachments/assets/c484064f-add6-46a7-93be-bb510665e00a


## Requirements

- macOS 14.0 (Sonoma) or later
- Xcode 15+
- Permissions: **Screen Recording** (at launch) and **Accessibility** (on first Start)

## Build

```bash
brew install xcodegen
cd BookOCRAgent
cp local.yml.example local.yml   # set your Apple Team ID (see below)
./build.sh Debug
```

Or open `BookOCRAgent.xcodeproj` in Xcode after running `xcodegen generate`.

## Code signing (local development)

TCC permissions (Screen Recording, Accessibility) are tied to the app signature. Ad-hoc signing resets them on every rebuild. Use a stable development signature:

1. `cp local.yml.example local.yml`
2. Set `DEVELOPMENT_TEAM` to your Apple Team ID (Xcode → Settings → Accounts)
3. `xcodegen generate && ./build.sh`

`local.yml` is gitignored and never committed.

After `xcodegen generate`, `BookOCRAgent.xcodeproj/project.pbxproj` may contain your team ID locally — do not commit those lines when publishing the repo.

## Usage

1. **First launch** — if Screen Recording is missing, the control panel guides you to System Settings
2. Bring your reader app to the front (e.g. Kindle, Preview, Books)
3. A default OCR region is already set: hover the control panel or region to show it; drag or resize as needed
4. **Options** — page-turn key and post-turn delay
5. Click **Start** — Accessibility is required on first use for automatic page turns
6. **Pause** — stops the scan loop

## Output

Recognized text accumulates in the control panel editor. Click **Save** to write a plain-text `.txt` file via the system save dialog (suggested name based on the reader window title).

## Permissions

### Screen Recording (at launch)

BookOCR checks permission via ScreenCaptureKit. If not granted, use **Enable Screen Recording...** in the control panel, then verify in:

System Settings → Privacy & Security → Screen Recording → BookOCRAgent

### Accessibility (on first Start)

Required to send the page-turn key to the reader app. Requested only when you click **Start**, not at app launch.

System Settings → Privacy & Security → Accessibility → BookOCRAgent

Restart the app after granting permissions manually in System Settings.

## Security model

BookOCR is a local-only utility:

- **No network** — no telemetry, analytics, or remote APIs
- **On-device OCR** — Apple Vision processes captured pixels locally
- **Screen capture** — captures only the selected reader window via ScreenCaptureKit
- **Synthetic keystrokes** — sends the configured page-turn key to the frontmost reader app (requires Accessibility)
- **No sandbox** — required for `CGEvent.post`; see `BookOCRAgent.entitlements`
- **Data storage** — profile settings in UserDefaults; scan text stays in memory until you save

Grant only the permissions you need. Review the source before building if you are security-conscious.

## Release signing and notarization

```bash
./build.sh Release
SIGN_IDENTITY="Developer ID Application: YOUR NAME" ./scripts/sign.sh

# Notarize (requires notarytool keychain profile)
xcrun notarytool submit BookOCRAgent.zip --keychain-profile "notary" --wait
xcrun stapler staple BookOCRAgent.app
```

## License

MIT — see [LICENSE](LICENSE).
