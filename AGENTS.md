# PreConnect Agent Guide

## Product

PreConnect is a Flutter academic companion for BRAC University students. Supported outputs are Android APK/AAB, iOS, macOS, Flutter web, Chrome extension, Firefox extension, and Safari extension. Linux and Windows users are welcome contributors and can run shared Dart checks, tests, Android, and web work. The repository does not produce Linux or Windows desktop applications.

## Requirements

- Flutter stable; the app requires Dart 3.8.1 or newer and MCP requires Dart 3.9 or newer
- Git
- Android Studio, Android SDK 37.0, and a compatible JDK for Android
- Xcode 27 or later (iOS 27 SDK) on macOS for iOS and macOS
- Chrome for extension testing
- Ruby and Bundler only for Fastlane release or store tasks
- Node.js only for Firefox publishing automation

Windows contributors should use WSL or Git Bash for repository shell scripts. iOS and macOS builds require macOS and Xcode.

## Setup

```bash
flutter doctor -v
flutter pub get
cp .env.example .env
flutter devices
```

The app runs without production credentials. Never commit `.env`, signing files, tokens, provisioning profiles, private student data, or generated credentials.

## Entry Points

- `lib/main.dart`: Android, iOS, and macOS
- `web/extension_app.dart`: Chrome and Firefox extension UI
- `web/background.dart`: extension background worker
- `lib/app.dart`: bootstrap, routing, platform bridges, and application lifecycle
- `lib/api`: remote services and repositories
- `lib/model`: shared domain models
- `lib/pages`: presentation
- `lib/tools`: storage, HTTP, native bridges, and shared utilities
- `test`: automated tests
- `tool`: release and extension scripts

The app uses no on-device database engine, no Cloud Firestore or Firebase Realtime Database, and 0 tracking/analytics SDKs. Chat is the only remote store: it runs on PreConnect's own PocketBase server (`pb.preconnect.app`) through the official `pocketbase` SDK, and messages are deleted after 180 days. Keep API and storage layers independent of pages. Keep navigation and dialogs in presentation bridges. Store authentication tokens, Wi-Fi credentials, and other secrets through `FlutterSecureStorage`; use `AppStorage` only for non-sensitive settings and caches. Surface persistence failures instead of swallowing them.

## Run

```bash
flutter run --dart-define-from-file=.env
flutter run -d chrome --dart-define-from-file=.env
```

Use the packaged extension build for extension-specific behavior:

```bash
./tool/build_extension.sh
```

Load `build/chrome-extension` from `chrome://extensions`. Firefox output is `build/firefox-extension`. Safari output is `build/safari-extension`; `./tool/build_safari.sh` wraps it in a Mac app signed with the Developer ID certificate (macOS and Xcode only). Releases also notarize that app when `DEVELOPER_ID_P12_BASE64` and `DEVELOPER_ID_P12_PASSWORD` are set.

## Build

Android APK:

```bash
flutter build apk --release --split-per-abi --target-platform android-arm,android-arm64 --tree-shake-icons --obfuscate --split-debug-info=build/symbols/android --extra-gen-snapshot-options=--strip --dart-define-from-file=.env
```

Android AAB:

```bash
./tool/build_android.sh aab
```

iOS unsigned contributor build:

```bash
flutter build ios --release --no-codesign --tree-shake-icons --obfuscate --split-debug-info=build/symbols/ios --extra-gen-snapshot-options=--strip --dart-define-from-file=.env
```

iOS signed maintainer build:

```bash
flutter build ipa --release --tree-shake-icons --obfuscate --split-debug-info=build/symbols/ios --extra-gen-snapshot-options=--strip --dart-define-from-file=.env --export-options-plist=ios/ExportOptions.plist
```

macOS:

```bash
flutter build macos --release --tree-shake-icons --obfuscate --split-debug-info=build/symbols/macos --dart-define-from-file=.env
```

Web:

```bash
flutter build web --release --tree-shake-icons --csp --no-wasm-dry-run --no-web-resources-cdn --dart-define-from-file=.env
```

Chrome and Firefox extensions:

```bash
./tool/build_extension.sh
```

Android release signing uses `android/key.properties`, based on `android/key.properties.example`. Apple signed builds require matching certificates and provisioning profiles. Contributor verification should use unsigned iOS output when signing material is unavailable.

## Verification

Run after every code change:

```bash
dart format --output=none --set-exit-if-changed lib web test
flutter analyze
flutter test
```

Run the affected platform build after changing native configuration, dependencies, manifests, entitlements, release scripts, or platform channels. Run `./tool/build_extension.sh` after changing `web`, conditional web implementations, Firebase web setup, CanvasKit loading, or extension manifests.

## Repository Rules

- Preserve existing user changes and inspect the worktree before editing.
- Do not write comments in code: no line, block, doc, or commented-out code comments in any language. Remove existing ones when editing a file, and keep only behavior-changing tool directives and required license headers.
- Keep changes focused and avoid unrelated refactors.
- Keep one pull request focused on one bug, feature, or maintenance concern.
- Do not manually bump versions; release automation owns version changes.
- Update `CHANGELOG.md` in the same change as every update students can notice, then run `./tool/store_notes.sh`.
- Use meaningful snake_case filenames with no more than two words.
- Use Title Case for document headings, workflow display names, issue-form names, and short labels. Use sentence case for descriptions, messages, release notes, and full questions. Preserve official product casing.
- Reuse existing services, widgets, models, and constants before adding another abstraction.
- Do not add fallback pages, duplicate navigation paths, silent exception handling, committed secrets, or generated build files.
- Do not edit generated Flutter, CocoaPods, Swift Package Manager, Gradle, or build output files.
- Do not use real student credentials, IDs, schedules, tokens, or account screenshots in tests, issues, logs, or fixtures.
- Keep browser-extension CanvasKit and Firebase resources local and compatible with extension CSP.
- Update tests when authentication, logout, refresh, storage, cache invalidation, FCM, schedules, or platform-channel behavior changes.
- Preserve GPL-3.0 notices and use license-compatible dependencies.
- Treat the PreConnect name, logo, icon, screenshots, and release branding under `TRADEMARKS.md`; forks must not imply official status.
- Describe PreConnect as a student-run project and do not imply BRAC University endorsement.
- Send vulnerabilities and sensitive reports through `SECURITY.md`, never a public issue.
- Follow `CODE_OF_CONDUCT.md` in issues, reviews, discussions, and project spaces.
- Report skipped validation and the exact reason.

## UI Patterns

- Pick lists (Section Swap, Extra Classes, Wishlist, and any new list where the user ticks items) use the class schedule card: `ScheduleEntryCard` or an `AppCard` row from `lib/pages/shared_widgets/entry_card.dart`, with a trailing `PickTick`. The whole card is the tap target, picked cards are highlighted in `AppPalette.primary`, and items that cannot be picked are dimmed instead of hidden.
- Show seats as `(consumed/capacity)` on one line by passing `singleLine` or a `trailing` widget to `ScheduleEntryCard`.
- Inside bottom sheets, show limits and errors inline under the action, never as a snackbar, because snackbars render behind the sheet.
- Free Labs and Extra Classes read the running semester from `SeatStatusService.runningSections` (`api.preconnect.app/freelabs.json`). Seat Status and advising read registration data from `preloadData` (`connect.json`). Neither calls BRAC University servers directly.

## Agent Workflow

Use the repository skill at `.agents/skills/contributor/SKILL.md` for feature ideas, bug fixes, issue triage, reviews, documentation, platform work, and releases. Agents that do not discover repository skills automatically must read that file before performing those workflows.

Use `.agents/skills/changelog/SKILL.md` with every update and before every commit, push, or release to keep the changelog and store notes current.

## MCP

The repository uses the official Dart and Flutter MCP server provided by the installed Dart SDK. Project adapters are committed for Claude Code and VS Code/Copilot. Restart the agent or editor after cloning, trust the repository when requested, and verify the `dart` server with the client's MCP status command.
