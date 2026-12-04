# GTN2 App Shell and Downloadable Game Package

Status: Runtime foundation implemented; live package publishing/configuration and end-to-end delivery verification remain open  
Targets: Android and Windows  
Host runtime: Flutter / Dart  
Game UI: JUI v1 rendered as native Flutter widgets  
Game scripting: Lua through the isolate-backed, restricted Lua sandbox

## Product model

**GTN2 is the installed runtime. The separately versioned game package is the game content.**

The APK/desktop app is not an empty downloader. It contains the Flutter shell, native Material 3 Expressive UI, JUI parser and Flutter renderer, Lua interpreter/sandbox, networking, package signature and hash verification, local package storage, save management, and a small bundled recovery package. The downloaded package supplies screens, game catalogs, localization, assets and bounded Lua scripts.

The runtime and game package have separate versions. A content update should not require a new APK unless the runtime API, native platform integration, security boundary or shipped interpreter changes.

## First launch and returning launch

First launch:

1. Show the GTN2 welcome screen.
2. Create the local player profile.
3. Show the game-resource download confirmation.
4. Download the signed package when the build has a package URL and public verification key configured.
5. Display streamed byte progress and the current file; allow cancellation.
6. Verify the signed manifest, compatibility, file sizes, paths, hashes, JUI screens and Lua entry contract.
7. Activate only a fully verified package and launch its JUI entry screen.
8. If remote delivery is not configured or fails, validate and use the bundled recovery package. Do not silently mark an unverified package as installed.

Returning launch:

1. Load the last verified installed package, or the bundled recovery package, from local storage.
2. Validate its signature and files before rendering.
3. Start the game without waiting for the network.
4. Check for a newer package in the background. A failed update leaves the current package active.

The current profile store is still a single local profile. A real multi-profile selector and per-profile save binding are not implemented yet.

## Implemented runtime foundation

- `GamePackageRepository` validates package identity, manifest schema, runtime compatibility, unique safe paths, file and package size limits, exact byte lengths, SHA-256 digests, JSON schemas, JUI entry screen and Lua syntax.
- `GamePackageRemoteUpdater` performs HTTPS-only requests; verifies the RSA-SHA256 signed envelope against a build-configured DER public key; follows only allowlisted GitHub Release asset redirects; downloads signed, named assets into staging; reports progress; supports cancellation; verifies file hashes; and records package activation/high-water versions.
- Active package loading re-verifies the signed manifest and every declared file. Corrupt activation records are skipped so the previous verified package can be selected.
- Returning startup loads local content first and performs the network update check afterward.
- First-run onboarding invokes the updater and exposes progress/cancel controls. A verified bundled package is the offline recovery path.
- `JuiScreenRenderer` maps the supported JUI v1 node set to native Flutter widgets. JUI actions are passed to Dart and checked against the host's explicit action allowlist.
- `GamePackageRuntime` executes the package entry script in the existing isolate-backed Lua sandbox with no host capabilities, then validates its package ID, runtime API, entry screen and registered action declarations.
- `tools/publish_game_package.py` builds the package manifest, calculates SHA-256 hashes and signs the exact manifest payload with an external RSA private key using OpenSSL.

## Package contract

The manifest records:

- Package ID, package version and revision.
- Minimum and maximum runtime API.
- Entry screen ID.
- Exact total byte count.
- Per-file relative path, kind, byte length and SHA-256 digest.

Supported kinds are `ui`, `catalog`, `localization`, `lua`, `image`, `audio` and `font`. Paths are relative, unique and traversal-safe. The signed envelope contains base64-encoded exact manifest bytes and the RSA-SHA256 signature.

Example layout:

~~~text
gtn-game-package/
  signed_manifest.json
  manifest.json
  screens/
    game_play.jui
    upgrades.jui
  content/
    economy.json
    upgrades.json
    milestones.json
  localization/
    en_us.json
  scripts/
    game_package.lua
  assets/
    backgrounds/
    effects/
    audio/
~~~

## Trust and execution boundaries

Dart remains authoritative for random target generation, guess validation, reward calculations, currency transactions, purchases, prestige, save migration and platform side effects. JUI can request only registered host actions. The current entry script is a data contract, not an authority to mutate progression.

Lua runs in a disposable isolate with a bounded execution budget, bounded input/output and a deliberately small capability surface. The package entry contract currently runs with no capabilities. The sandbox removes filesystem, process, package-loading, dynamic-loading and debug access. Script results are untrusted data and must be validated by Dart before use.

Do not download Dart AOT/JIT, DEX, JAR, SO, native libraries or replacement app binaries. Interpreted scripts can still be subject to platform-store executable-code policies; review the intended distribution model before publishing remote Lua updates. Keep signing private keys outside the repository and outside the app.

## Publishing and build configuration

Game packages are hosted directly by **GitHub Releases**. No external package server, storage bucket or custom domain is required.

Create an RSA keypair once outside the repository. Store the PEM private key as the GitHub Actions repository secret `GTN2_PACKAGE_SIGNING_PRIVATE_KEY_PEM`. Store only the base64 DER SubjectPublicKeyInfo public key as repository variable `GTN2_GAME_PACKAGE_PUBLIC_KEY_BASE64`.

Run the GitHub Actions workflow `Publish Game Package` manually with a package version and immutable revision. It validates the source, signs the manifest, creates flattened release assets and publishes a release tagged `game-v<version>-r<revision>`. The workflow uses the built-in `GITHUB_TOKEN` with `contents: write`.

The stable manifest URL is `https://github.com/ne0gl1tch20/gtn-2/releases/download/game-stable/signed_manifest.json`. Its signed `releaseTag` points to the immutable versioned prerelease, and each logical package path maps to a flat asset name in that release. The updater accepts only HTTPS redirects from the repository release endpoint to GitHub's official `githubusercontent.com` asset hosts, then verifies the signature, exact lengths and SHA-256 hashes.

Android/Windows builds embed the stable manifest URL and public key. The private key is never included in builds or package assets. If the public key is absent, remote delivery fails closed and the bundled recovery package remains available.

## Known boundaries before the actual game build

- The bundled package is a small runtime smoke-test package, not the finished incremental game.
- The JUI renderer supports the current bounded v1 widget set; it is not a general-purpose HTML or Flutter code loader.
- The package Lua entry script is validated and executed as a contract. Actual game behavior, content hooks and carefully designed host APIs still need to be built.
- The package publisher exists, but signing-key generation/rotation, deployment, staged rollout and a real hosted package feed have not been exercised.
- Full HTTPS integration tests for install, interruption, cancellation, signature failure, hash failure, downgrade and rollback remain open.
- Multi-profile selection and profile-to-save isolation remain open.
- The visible game still uses legacy-heavy gameplay orchestration. The incremental economy rebuild and retirement of RPG systems are the next product phase, not part of this runtime foundation.

## Foundation acceptance checks

- First launch can prepare and validate the bundled recovery package offline.
- Configured first launch downloads a signed package with progress and cancellation.
- Invalid signatures, hashes, paths, sizes, schemas, runtime versions and Lua contracts are rejected.
- Returning launch renders a verified local package before checking for updates.
- A failed background update does not replace the current active package.
- JUI actions cannot call unregistered Dart host actions.
- Android and Windows use the same manifest, package format, Lua sandbox and save/economy authority.
