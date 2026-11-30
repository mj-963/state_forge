# Changelog

## 0.2.0 - 2026-11-30

### Fixed

- Depended on `state_forge` ^0.1.2, so it could not be added to an app on
  `state_forge` 0.2 or later. It now depends only on `state_forge_core`
  (^0.2.0), where `ForgeStorageAdapter` lives, so it works with any
  `state_forge` built on that core and with pure Dart `state_forge_core` apps.

## 0.1.1 - 2026-06-07

### Fixed

- Updated package metadata with reachable repository, issue tracker, and
  documentation links for pub.dev scoring.
- Updated installation examples and dependency constraints for the latest
  `state_forge` patch release.
- Raised the `shared_preferences` lower bound to the first version that
  provides `SharedPreferencesAsync`.
- Added a package example and library documentation for pub.dev scoring.
- Updated the MIT license copyright holder to Marcus Jacob.

## 0.1.0 - 2026-06-07

### Added

- Initial SharedPreferences storage adapter for StateForge.
- `SharedPreferencesForgeStorage` for JSON object read, write, and delete.
- `useSharedPreferencesStorage()` helper to configure `StateForge.storage`.
