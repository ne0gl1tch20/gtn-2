# GTN2 Remote Resource Delivery Plan

Status: implementation foundation exists; production feed is not deployed or configured.
Owner: GTN2 app shell and release workflow.
Source of truth: `docs/FINITE_PARITY_PLAN.md` and `docs/GTN2_GAME_PACKAGE_ARCHITECTURE.md`.

## Decision

Use a static HTTPS origin for public, signed, versioned game packages. The app shell remains the trusted executable. The feed contains only declarative JUI screens, validated JSON catalogs, localization, media/fonts and bounded Lua content interpreted by the runtime already shipped in the app.

Recommended first deployment: a dedicated Cloudflare R2 bucket exposed through one custom HTTPS hostname. This provides stable same-origin object URLs, immutable versioned paths and a simple static publishing target. A static web host with equivalent immutable-object and HTTPS behavior is acceptable. Do not use a GitHub Release asset URL as the manifest origin unless redirect behavior is changed and explicitly tested: the current updater intentionally rejects cross-origin/redirected delivery.

No hosting account, domain, signing private key or repository variables are available to this code change. Deployment must remain a gated external operation until those exist.

## Feed layout

Publish immutable package versions. Never overwrite an already published version/revision.

```text
https://packages.example.com/gtn2/
  stable/
    signed_manifest.json
  packages/
    1/
      1/
        manifest.json
        screens/game_play.jui
        content/economy.json
        content/upgrades.json
        localization/en_us.json
        scripts/game_package.lua
        assets/...
    1/
      2/
        ...
```

The stable channel manifest is the only mutable object. Each signed manifest lists exact relative paths, byte lengths, SHA-256 digests, runtime API range and package version/revision. Package objects are immutable and served from the same HTTPS origin. Configure correct content types, CORS only if a future client requires it, and cache immutable version paths aggressively. Keep the channel manifest short-lived or revalidated.

## Signing and trust

1. Generate an RSA signing keypair in a secure environment outside the source repository and outside CI logs.
2. Keep the private key in a managed secret store or offline signing machine. Never commit it, put it in app assets or pass it as a build define.
3. Publish only the DER SubjectPublicKeyInfo public key, base64 encoded, as the build-time trust anchor.
4. Sign the exact UTF-8 manifest payload with RSA-SHA256 using `tools/publish_game_package.py`.
5. Record key ID/fingerprint and package version in the release record. Plan key rotation before the first public release; rotation requires a runtime trust-update strategy and must not silently replace the pinned key.
6. Reject invalid signatures, unknown package IDs, incompatible runtime APIs, unsafe paths, excess sizes, hash/length mismatches and downgrades.

## App build configuration

Set these GitHub Actions repository variables only after the public feed and public key are deployed:

- `GTN2_GAME_PACKAGE_MANIFEST_URL`: exact HTTPS URL to the channel's `signed_manifest.json`.
- `GTN2_GAME_PACKAGE_PUBLIC_KEY_BASE64`: base64 DER SubjectPublicKeyInfo public key.

The build embeds only these public values. No private signing material belongs in Actions variables, repository variables or the APK/desktop build.

With variables absent, first launch must use the verified bundled recovery package and returning launches must continue offline. This fail-closed behavior is intentional.

## Publishing workflow

1. Build the content source in a clean workspace from reviewed JUI, JSON, locale and media files.
2. Run package schema validation and JUI/Lua validation before signing.
3. Run `tools/publish_game_package.py --source ./game-package --output ./published-package --private-key <secure-key-path> --version N --revision R`.
4. Verify the output manifest and signature with the public key before upload.
5. Upload all immutable package objects first.
6. Fetch each uploaded object and compare its byte length and SHA-256 with the signed manifest.
7. Publish `stable/signed_manifest.json` last. This is the channel promotion step.
8. Run an install test on Android and Windows against the production HTTPS origin.
9. Retain the previous stable manifest and all referenced package objects for rollback.

Never publish the channel pointer before all referenced objects are available and verified.

## Release channels and rollback

- `stable` is the default channel for normal players.
- `preview` may be added later as a separate manifest URL, never as an implicit production switch.
- Promote by replacing only the channel manifest with a newly signed, higher version/revision.
- Rollback by publishing a new, higher package revision containing the previous known-good content. Do not lower the package version: the client anti-rollback high-water mark intentionally rejects downgrades.
- Keep at least the current and previous known-good package objects available.
- A failed download, verification or activation must leave the currently active package playable.

## Required automated acceptance tests

- Fresh install: successful signed download, progress, verification and activation.
- No feed configuration: bundled recovery package launches.
- Offline returning launch: last verified package launches before network access.
- Interrupted download and cancellation: staging is discarded; active package is unchanged.
- Invalid signature, invalid hash, wrong byte length, path traversal and oversized package: rejected.
- Wrong package ID or incompatible runtime API: rejected.
- Downgrade and replayed older channel manifest: rejected.
- Corrupt activation metadata: previous verified package is selected.
- New package with missing resource: rejected before activation.
- Android and Windows: same package manifest and signature accepted; local package remains playable in airplane mode.

## Production activation checklist

- [ ] Hosting account and dedicated package hostname exist.
- [ ] HTTPS certificate is valid and direct object requests do not redirect across origins.
- [ ] RSA keypair is generated; private key is stored securely and backed up.
- [ ] Public key is fingerprinted and encoded for build configuration.
- [ ] First real incremental-game package passes local validation and signing.
- [ ] Immutable package objects are uploaded and re-fetched for hash verification.
- [ ] Stable manifest is published last.
- [ ] Repository variables are configured and a new Android/Windows build is produced.
- [ ] Production install/update/rollback tests pass on both platforms.
- [ ] Key rotation and incident rollback procedure are documented.

## Current blockers

The code repository does not contain credentials or a live hosting account. The production feed cannot be deployed or configured by a source-code commit alone. Until the external checklist is completed, the app must retain its bundled recovery package as the playable source of truth.
