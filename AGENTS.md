# Agent instructions

Guidance for coding agents working in `madmax755/clock` (Daybreak, `com.maxkendall.daybreak`).

## Toolchain
- **Flutter / Android:** if `flutter`, `java`, or `ANDROID_HOME` are missing from `PATH`, run `source ~/sdks/env.sh` first (`~/sdks/flutter`, `~/sdks/java`, `~/sdks/android`).
- **iOS builds:** run on GitHub Actions (`ios*.yml`), not on Linux.
- Always work in a dedicated git worktree on a feature branch from `origin/main` and open a PR.

## Commands
```bash
flutter pub get --enforce-lockfile
flutter analyze --no-pub
TZ=America/New_York dart run tool/check_calendar.dart
flutter test --no-pub
```
- Run `flutter analyze --no-pub`, `tool/check_calendar.dart`, and relevant tests before pushing. On constrained hosts, avoid high test sharding (`--concurrency=2` max).

## Public website & licensing
- `site/` is plain HTML/CSS for `https://daybreak.maxkendall.com`: no build step, no framework, no third-party CDNs/analytics, self-hosted fonts.
- Root repo is **MIT**; helper scripts in `tool/` remain **GPL-3.0** (`tool/LICENSE`); bundled fonts are SIL OFL 1.1.
- Every claim on `site/` must match the actual code and published APK manifest.
- Download links on `site/` should point to `https://github.com/madmax755/clock/releases` (not `/releases/latest`, which 404s when the newest release is a prerelease).

## Releases
- **Android prereleases:** once checks pass on `main`, publish Daybreak Android APK updates as GitHub prereleases **without asking for repeated approval each time**. Verify the downloaded APK asset matches the expected version before announcing.
- Never claim physical-phone alarm ringing, camera, or NFC behavior was tested unless actually run on hardware.
