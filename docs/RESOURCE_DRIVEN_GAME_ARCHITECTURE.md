# GTN2 Resource-Driven Game Architecture

**Status:** Accepted product direction, implementation in progress.
**Decision date:** 2026-12-03
**Applies to:** Android and Windows GTN2.
**Supersedes:** The 2026-11-16 assumption that all player-facing game UI and game content must ship inside the Flutter application bundle. It does not replace the frozen GTN1 parity inventory or the Flutter + Dart host decision.

## Product goal

GTN2 is a small native application foundation that installs and runs a separately versioned game package. The experience should resemble the content-delivery model of a large live game: the installed application owns the stable platform shell and update machinery, while versioned remote resources provide the game UI, catalogs, Lua scripts, localization, media and other content.

The first installed APK is intentionally small relative to the complete game. It is not an empty screen and it is not a WebView. It must contain everything needed to start, recover, download, verify and render an installed game package.

## First-launch experience

1. **Welcome to GTN2** — explain that the game content must be installed.
2. **Choose profile** — create or select a local player profile. Profile data remains on-device.
3. **Download resources** — show package version, download size and storage requirement; require confirmation before network transfer.
4. **Downloading** — show progress, allow cancellation, retain the previous working package and safely resume or restart interrupted downloads.
5. **Verifying** — validate the signed manifest, compatibility, every file's size and SHA-256 digest, and the package's complete file inventory.
6. **Installing** — extract into a staging directory, validate required entry points and atomically activate the package.
7. **Starting GTN2** — load the package's entry screen through the native Jarrlyy UI renderer and initialize registered game systems.
8. **Home** — launch the actual game, not a placeholder or setup screen.

On later launches, load the active verified package offline. Check for updates in the background or through an explicit update action; never require a network connection merely to open an already installed game.

## Installed application responsibilities

The native Flutter/Dart application remains responsible for:
- Android and Windows lifecycle, navigation, accessibility, input and platform APIs.
- Welcome/profile/resource setup and recovery screens.
- HTTPS transport, download progress, cancellation and bounded retries.
- Manifest signature verification and per-file integrity checks.
- Safe archive extraction, path traversal rejection, staging, atomic activation and rollback.
- Package compatibility checks, active-package metadata and last-known-good retention.
- The Jarrlyy UI parser, schema validator, binding resolver and native Flutter renderer.
- A restricted Lua runtime bridge with explicit host APIs and resource quotas.
- Save storage, profile storage and authoritative validation of economy, rewards and progression transactions.

The installed application must remain capable of showing a useful recovery/update screen if no valid game package exists.

## Downloaded game package

A versioned package may contain:
- manifest.json — schema version, package ID/version, minimum host version, engine API versions, entry screen, file inventory, byte sizes and SHA-256 hashes.
- signature — detached signature over canonical manifest bytes, verified against a public key pinned in the application.
- ui/**/*.jui — declarative Jarrlyy UI screens and reusable components.
- scripts/**/*.lua — sandboxed game-content scripts using only explicitly registered host APIs.
- locales/**/*.json — translations and text catalogs.
- data/**/*.json — game catalogs, balance tables, progression definitions and other validated content.
- assets/** — images, fonts, audio and other media referenced by the package.

The package is data/content, not an executable application replacement. It cannot ship arbitrary Dart, native libraries, JavaScript, shell commands or unrestricted network code. Lua scripts cannot access the filesystem, process, sockets, reflection or unregistered host APIs.

## Runtime and authority boundaries

- Flutter is the native renderer on Android and Windows. Do not use a WebView as the game UI.
- Jarrlyy UI scripts describe structure, style tokens, text keys, assets, typed bindings and named user intents. They do not contain arbitrary executable expressions.
- Lua provides sandboxed, versioned content/gameplay extensions. It may request registered operations; the Dart host validates every request and remains authoritative for saves, rewards, currencies, purchases, permissions and irreversible side effects.
- The JUI and Lua APIs are versioned independently. A package is rejected before activation when its required host or API version is unsupported.
- The runtime must support deterministic diagnostics and fail closed. An invalid screen or script must not corrupt saves or disable package recovery.

## Package update transaction

1. Fetch package metadata only from the configured HTTPS release endpoint.
2. Validate the signed manifest and host/API compatibility before downloading package files.
3. Download into a unique temporary staging location with explicit size limits and progress reporting.
4. Verify the exact file inventory, path safety, file sizes and SHA-256 hashes.
5. Parse/validate required JUI entry screens, schemas and Lua manifests before activation.
6. Atomically switch the active-package pointer only after all checks pass.
7. Keep the previous verified package as last-known-good until the new package has successfully booted.
8. If startup validation fails, roll back to the previous package and show a recoverable diagnostic.
9. Never delete user saves when replacing or rolling back game resources.

A package download must not be confused with an APK/application update. They are separate channels with separate manifests, compatibility rules and rollback behavior.

## Storage layout

Use app-private application-support storage, not the install directory or public Downloads folder. The logical layout is:

    gtn2/
      profiles/
      saves/
      packages/
        staging/
        versions/
          <package-version>/
        active.json
        last-known-good.json
      logs/

The active and last-known-good metadata files must use atomic writes and recovery copies. Package versions are immutable after verification.

## Delivery sequence

### Foundation A — boot and package model
- Add a startup coordinator with explicit states: checking profile, onboarding, checking installed package, ready, recovery.
- Add profile selection/creation before resource installation.
- Add package manifest models, schema validation and pinned-signature verification.
- Add a package repository abstraction with a local bundled development fixture and remote HTTPS source.
- Add persistent active/last-known-good package metadata.

### Foundation B — secure downloader and activation
- Implement streaming downloads, progress, cancellation, size limits and bounded retry behavior.
- Implement safe extraction and complete file inventory verification.
- Implement staging, atomic activation, offline package discovery and rollback.
- Test interruption, corrupt files, invalid signatures, incompatible versions, path traversal and failed startup rollback.

### Foundation C — resource-driven runtime
- Load JUI screens from the active package and render through Flutter.
- Resolve typed bindings/actions through a registered Dart host contract.
- Load Lua scripts from the active package through the sandbox; expose only registered APIs and enforce instruction/time/memory limits where supported.
- Load localization, catalogs and media from the active package with explicit missing-resource diagnostics.
- Keep one minimal native recovery screen independent of package resources.

### Foundation D — migrate the real game
- Move the actual GTN1-derived screens, catalogs, locales, Lua scripts and media into the package.
- Preserve the frozen GTN1 parity scope and validate each migrated behavior against the pinned source.
- Remove duplicate bundled game assets only after package-backed runtime parity is proven.
- Keep gameplay transactions and save compatibility stable across package upgrades.

### Foundation E — platform acceptance
- Verify Android and Windows first-run, restart/offline boot, interrupted download, update, rollback, storage and lifecycle behavior.
- Run formatting, analysis, focused tests, full tests and platform builds.
- Capture real Android and Windows runtime evidence before calling the foundation complete.

## Acceptance criteria

- A clean install displays the welcome screen and does not silently download large resources.
- The player can create/select a profile before accepting the resource download.
- A successful install starts the real GTN2 home screen from downloaded JUI.
- A fully installed package starts offline after process death and device restart.
- A failed or interrupted update never destroys the active working package or user saves.
- Invalid signatures, hashes, file inventories, archive paths, schemas or API versions are rejected.
- The game UI is rendered natively by Flutter; no WebView is required.
- Android and Windows use the same package format and validation rules, with platform-specific transport/storage adapters only where necessary.
- The resource package contains the actual game content; the APK is not merely a static mockup.
- GTN1 parity remains the product requirement. Resource delivery is the architecture, not permission to omit game systems or replace real functionality with placeholders.
