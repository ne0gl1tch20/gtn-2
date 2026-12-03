# GTN2 App Shell and Downloadable Game Package

Status: Approved architecture; bundled starter loader implemented; remote delivery remains roadmap  
Targets: Android and Windows  
Host runtime: Flutter / Dart  
Package model: Signed declarative content + sandboxed interpreted extensions

## Product model

The installed app is the trusted GTN2 Shell. It is not an empty downloader: it contains the Flutter runtime, native navigation and design system, storage, network client, package verifier, save system, game rules/economy engine and bundled starter package. The independently versioned GuessTheNumber Game Package supplies screen definitions, content, balance catalogs, localization, images, audio and other non-executable resources.

This separates app releases from game-content releases without turning the Android app into a remote executable-code loader.

## Implementation status

The app currently bundles a starter package under `assets/game_package/`. `GamePackageRepository` validates its manifest identity, schema/runtime compatibility, duplicate paths, path traversal, per-file and total byte limits, exact file lengths, SHA-256 digests, JSON schema markers and the JUI entry screen before it reports the package as loaded. First-launch confirmation now runs this validation before persisting resource setup completion. Returning profiles re-verify the bundled package on startup.

This is a local bootstrap only. It does not fetch a remote manifest, verify a remote signature, download content, persist an installed package directory, or atomically activate/rollback a new package. The bundled package is trusted as part of the installed app; remote packages must use the signed-envelope design below before activation.

## Launch lifecycle

1. Initialize native shell and local storage.
2. Load the bundled starter package or last-known-good installed package.
3. Render a useful startup/play screen immediately; never wait indefinitely for network.
4. In the background, fetch the package manifest over HTTPS if online and updates are enabled.
5. Compare package version, runtime API compatibility and anti-rollback high-water mark.
6. Download missing/changed files to a staging directory. Show determinate progress when content length is known; expose retry and cancel.
7. Validate signature, schema, package identity, version, file paths, per-file size, total package size, SHA-256 hashes and resource references.
8. Parse and validate every declarative screen/content document before activation.
9. Atomically switch the active-package pointer. Retain the prior verified package.
10. If download, validation, parse or activation fails, keep the prior package and show non-blocking status. If no installed package exists, use the bundled starter package.
11. Save last successful check time and package version; use bounded retry/backoff rather than downloading the same files every launch.

## Package manifest schema v1

Illustrative contract; freeze with tests before publisher implementation:

~~~json
{
  "schemaVersion": 1,
  "packageId": "com.jarrlyyy.guessthenumber.game",
  "packageVersion": 1,
  "revision": 1,
  "minRuntimeApi": 1,
  "maxRuntimeApi": 1,
  "entryScreen": "game.play",
  "totalBytes": 0,
  "files": [
    {
      "path": "screens/game_play.jui",
      "kind": "ui",
      "bytes": 0,
      "sha256": "lowercase-64-character-sha256"
    },
    {
      "path": "content/upgrades.json",
      "kind": "catalog",
      "bytes": 0,
      "sha256": "lowercase-64-character-sha256"
    }
  ]
}
~~~

The manifest is wrapped in a signed envelope. Pin the signature algorithm and key-rotation contract before implementation; reuse the existing RSA-SHA256 LiveOps signing pipeline where possible rather than inventing a second trust system. The private signing key never ships in the app or repository.

## Package file types

Allowed:
- Declarative .jui screen documents parsed by the bundled Jarrlyy UI runtime. No eval, expressions, arbitrary functions, loops, direct network, filesystem or platform-channel access.
- JSON game catalogs and balance/configuration data validated against fixed schemas.
- Localization JSON.
- Images, vector artwork, audio and approved fonts.
- Bounded Lua scripts only through the existing isolated sandbox and only for approved data-selection/presentation use cases. Scripts cannot change money, reward outcomes, saves, purchases, random targets or host permissions.

Forbidden:
- Dart source or AOT/JIT snapshots downloaded after installation.
- DEX, JAR, SO, native libraries, executable binaries or app self-update payloads.
- Arbitrary JavaScript, HTML/WebView application shells or remote code that can call Android APIs.
- Scripts that create new host actions, access filesystem/network/processes or mutate progression/save objects.

Dart is authoritative for number generation, guess validation, reward calculations, transactions, upgrade effects, automation scheduling, prestige, save migration and platform integration. The package may request a registered action; Dart validates and executes it.

## Integrity and compatibility

- HTTPS only, with a pinned/allowlisted package origin.
- Signed manifest; verify signature before trusting file metadata.
- SHA-256 verification of exact downloaded bytes.
- Reject path traversal, absolute paths, duplicate paths, symlinks, unknown file kinds and oversized files/packages.
- Reject incompatible runtime API/schema versions and package downgrades.
- Verify all required files and screen references before activation.
- Stage separately and atomically activate only a complete verified package.
- Retain last-known-good package and roll back automatically on activation failure.
- Never modify files inside an active package.
- Store package state in app-private storage; do not expose downloaded package files to other apps.
- Keep offline starter package bundled and available permanently.

## Android delivery

For large static assets distributed through Google Play, evaluate Play Asset Delivery (install-time, fast-follow or on-demand). Play Asset Delivery serves asset packs and does not deliver executable code. For independently published declarative content bundles, use the signed HTTPS package updater described above, subject to Play policy and security review. The app binary itself is updated only through Google Play or the platform's approved installer/update mechanism.

## Windows delivery

Use the same signed package manifest, file hashes, staging, activation and rollback contract in app-private/user-local storage. The native Flutter/Dart runtime and trusted host APIs remain installed with the application. Windows package updates do not replace the app executable.

## Suggested package layout

~~~text
gtn-game-package/
  manifest.json
  manifest.sig
  screens/
    game_play.jui
    upgrades.jui
    prestige.jui
  content/
    economy.json
    upgrades.json
    milestones.json
    automation.json
  localization/
    en_us.json
  assets/
    backgrounds/
    effects/
    audio/
~~~

## Implementation order

1. Define and test package manifest/envelope types.
2. Build local bundled starter package loader and schema validator.
3. Build HTTPS manifest client with timeouts, caching and retry policy.
4. Build streaming downloader with progress, cancellation and staging.
5. Verify signature and file hashes, including adversarial path/size cases.
6. Implement atomic active-package pointer, last-known-good retention and rollback.
7. Add launch UI state for checking/downloading/ready/offline/failure.
8. Add package publisher/validator tooling and CI.
9. Integrate declarative UI parser/renderer and allowlisted Dart host actions.
10. Add Android and Windows end-to-end tests, including airplane mode, interrupted download, bad signature, bad hash, downgrade, incompatible runtime, missing asset and rollback.

## Required tests

- First launch offline uses bundled starter package.
- Existing package opens immediately while a newer package is checked.
- No network never blocks play.
- Download progress is monotonic; cancel/retry leaves active package unchanged.
- Invalid signature, mismatched hash, malformed manifest, traversal path, duplicate file, oversize payload and incompatible API are rejected.
- Interrupted download never becomes active.
- Valid package activates atomically and persists across restart.
- Failed new package leaves previous version usable.
- A downgrade cannot lower anti-rollback high-water mark.
- Android and Windows render the same package and preserve the same save/economy semantics.
