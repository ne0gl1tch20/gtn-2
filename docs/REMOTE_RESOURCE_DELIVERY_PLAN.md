# GTN2 GitHub Release Resource Delivery Plan

Status: GitHub-native publishing implementation in progress.
Source of truth: `docs/FINITE_PARITY_PLAN.md` and `docs/GTN2_GAME_PACKAGE_ARCHITECTURE.md`.

## Decision

Use **GitHub Releases as the only remote game-package host**. Use GitHub Actions to validate, sign and publish each immutable package release. No Cloudflare, object-storage bucket, custom domain, third-party hosting account or paid hosting service is part of this design.

The installed Flutter app remains the trusted shell/runtime. Releases contain only declarative JUI screens, validated JSON catalogs, localization, media/fonts and bounded Lua interpreted by the runtime already shipped in the app. Never publish native executable code, replacement APKs or arbitrary Dart binaries as game content.

## Release layout

Each package version/revision is one immutable GitHub Release, for example:

```text
GitHub Release: game-v1-r1
  signed_manifest.json
  manifest.json
  gtn2-1-1-screens--game_play.jui
  gtn2-1-1-content--economy.json
  gtn2-1-1-content--upgrades.json
  gtn2-1-1-localization--en_us.json
  gtn2-1-1-scripts--game_package.lua
  ...
```

The signed manifest includes each logical in-package path and the exact flat GitHub Release asset name. Flat names avoid relying on directory paths in release-asset URLs. The signed envelope and every referenced file are uploaded to the same release. Package version/revision assets are immutable; never replace an existing release's contents.

The stable channel manifest lives at the fixed `game-stable` release tag:

```text
https://github.com/ne0gl1tch20/gtn-2/releases/download/game-stable/signed_manifest.json
```

Each signed package manifest contains its immutable `releaseTag` (for example, `game-v1-r1`). Package files are downloaded from that versioned prerelease. The `game-stable` release contains only the current signed channel manifest and is updated last after the versioned release assets have been uploaded and re-downloaded for hash verification. This keeps app releases and game-content releases from competing for GitHub's generic `latest` release pointer.

The updater follows only the expected GitHub release redirect chain: the repository's `github.com` release-download endpoint to GitHub's official release-asset storage hosts. It must reject HTTP, unrelated hosts, redirect loops, excess redirect hops and redirects to arbitrary third-party domains. The manifest signature and each file's byte length/SHA-256 remain authoritative.

## Signing and trust

1. Generate one RSA private/public keypair once in a secure local environment:

   ```sh
   openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out gtn2-package-private.pem
   openssl pkey -in gtn2-package-private.pem -pubout -outform DER | openssl base64 -A
   ```

   Keep the private PEM file locally. Copy only the base64 output from the second command into the public repository variable.
2. Store the PEM private key as the GitHub Actions repository secret `GTN2_PACKAGE_SIGNING_PRIVATE_KEY_PEM`. Do not commit it or print it in logs.
3. Store only the base64 DER SubjectPublicKeyInfo public key as the repository variable `GTN2_GAME_PACKAGE_PUBLIC_KEY_BASE64`.
4. Pin that public key into Android/Windows builds. The app never receives the private key.
5. Sign the exact UTF-8 manifest payload using RSA-SHA256.
6. Plan key rotation before public release; changing the pinned trust anchor requires an app update or a deliberate trust-rotation mechanism.

If the signing secret or public-key variable is absent, the publish workflow must fail before creating a release. Builds without the public key keep using the verified bundled recovery package.

## GitHub Actions publishing

A manual `workflow_dispatch` release workflow will:

1. Check out the selected content revision.
2. Validate package schemas, JUI/Lua and file/path/size limits.
3. Build signed manifest plus flattened release assets using `tools/publish_game_package.py`.
4. Verify the signature using the public key before publishing.
5. Create an immutable GitHub Release tagged `game-v<version>-r<revision>`.
6. Upload `signed_manifest.json`, `manifest.json` and every flattened package file asset.
7. Verify all expected assets exist on the release before reporting success.

Use the built-in `GITHUB_TOKEN` with `contents: write`; no personal access token or external deployment credential is needed. GitHub Actions and Releases have free usage/storage allowances, subject to GitHub's current limits and repository plan. Keep packages within the app's existing 20 MiB package limit and prune obsolete releases deliberately if storage limits require it.

## App configuration

- Manifest URL: `https://github.com/ne0gl1tch20/gtn-2/releases/latest/download/signed_manifest.json`
- Public key: repository variable `GTN2_GAME_PACKAGE_PUBLIC_KEY_BASE64`, passed into builds as a Dart define.
- Private key: repository secret `GTN2_PACKAGE_SIGNING_PRIVATE_KEY_PEM`, used only by the publishing workflow.

The updater must allow the GitHub release redirect chain without weakening signature/hash verification. It must map each logical manifest path to its signed flat `assetName` for release downloads. Bundled packages without `assetName` continue to use their existing local paths.

## Release channels and rollback

- The fixed `game-stable` release is the stable channel pointer; versioned `game-vN-rN` releases are immutable prereleases.
- A future preview channel can use prereleases and an explicit preview manifest URL.
- Promote by publishing a new, higher version/revision release.
- Roll back by publishing a new, higher revision containing the previous known-good content. Do not move the client high-water mark backward.
- Keep the previous known-good release available.
- A failed download, verification or activation leaves the currently active package playable offline.

## Required acceptance tests

- Fresh install downloads a signed GitHub Release package, reports progress and activates only after complete verification.
- No key/feed configuration uses the bundled recovery package.
- Returning launch loads the local verified package before checking GitHub.
- GitHub's release redirect chain succeeds; arbitrary external redirects, HTTP, loops and excessive hops fail.
- Invalid signature, hash, byte length, path, asset name, package size, package ID or runtime API fail closed.
- Interrupted download/cancellation leaves the active package unchanged.
- Downgrades/replayed old manifests are rejected.
- Android and Windows accept the same signed package and remain playable offline.

## Setup checklist

- [ ] Generate the RSA keypair locally; keep the private key out of the repository.
- [ ] Add `GTN2_PACKAGE_SIGNING_PRIVATE_KEY_PEM` as a GitHub Actions repository secret.
- [ ] Add `GTN2_GAME_PACKAGE_PUBLIC_KEY_BASE64` as a GitHub Actions repository variable.
- [ ] Confirm the app build uses the stable GitHub Release manifest URL.
- [ ] Run the publishing workflow for the first package version.
- [ ] Verify release assets and signed manifest.
- [ ] Test fresh install, update, offline launch and rollback on Android and Windows.

No external hosting account, domain or storage service is required.
