#!/usr/bin/env python3
"""Build and RSA-SHA256 sign a GTN2 declarative game package.

Requires Python 3 and OpenSSL. The private key is read from outside the
repository and is never copied into the published package.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import json
import shutil
import subprocess
import tempfile
from pathlib import Path, PurePosixPath

PACKAGE_ID = "com.jarrlyyy.guessthenumber.game"
RUNTIME_API = 1
MAX_FILE_BYTES = 5 * 1024 * 1024
MAX_PACKAGE_BYTES = 20 * 1024 * 1024
MAX_FILES = 64

KIND_BY_SUFFIX = {
    ".jui": "ui",
    ".lua": "lua",
    ".png": "image",
    ".jpg": "image",
    ".jpeg": "image",
    ".webp": "image",
    ".svg": "image",
    ".mp3": "audio",
    ".ogg": "audio",
    ".wav": "audio",
    ".m4a": "audio",
    ".ttf": "font",
    ".otf": "font",
}


def fail(message: str) -> None:
    raise SystemExit(message)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--private-key", type=Path, required=True)
    parser.add_argument("--version", type=int, required=True)
    parser.add_argument("--revision", type=int, default=1)
    parser.add_argument("--entry-screen", default="game.play")
    parser.add_argument("--package-id", default=PACKAGE_ID)
    parser.add_argument("--runtime-api", type=int, default=RUNTIME_API)
    args = parser.parse_args()

    source = args.source.resolve()
    output = args.output.resolve()
    private_key = args.private_key.resolve()
    if not source.is_dir():
        fail(f"Package source directory does not exist: {source}")
    if not private_key.is_file():
        fail(f"RSA private key does not exist: {private_key}")
    if args.version < 1 or args.revision < 1 or args.runtime_api < 1:
        fail("Version, revision and runtime API must be positive integers.")
    if output == source or source in output.parents:
        fail("Output directory must not be inside the source directory.")

    files = []
    release_asset_names = set()
    for path in sorted(source.rglob("*")):
        if path.is_symlink():
            fail(f"Symbolic links are not allowed: {path}")
        if not path.is_file():
            continue
        relative = path.relative_to(source).as_posix()
        safe = PurePosixPath(relative)
        if safe.is_absolute() or any(part in ("", ".", "..") for part in safe.parts):
            fail(f"Unsafe package path: {relative}")
        if relative in {"manifest.json", "signed_manifest.json"}:
            fail(f"Reserved package path: {relative}")
        suffix = path.suffix.lower()
        if suffix == ".json":
            kind = "localization" if relative.startswith("localization/") else "catalog"
        else:
            kind = KIND_BY_SUFFIX.get(suffix)
        if kind is None:
            fail(f"Unsupported package file type: {relative}")
        data = path.read_bytes()
        if len(data) > MAX_FILE_BYTES:
            fail(f"File exceeds {MAX_FILE_BYTES} bytes: {relative}")
        asset_name = (
            f"gtn2-{args.version}-{args.revision}-"
            f"{relative.replace('/', '--')}"
        )
        if len(asset_name) > 180:
            fail(f"Release asset name is too long: {relative}")
        if asset_name.casefold() in release_asset_names:
            fail(f"GitHub Release asset name collision: {asset_name}")
        release_asset_names.add(asset_name.casefold())
        files.append({
            "path": relative,
            "assetName": asset_name,
            "kind": kind,
            "bytes": len(data),
            "sha256": hashlib.sha256(data).hexdigest(),
        })

    if not files or len(files) > MAX_FILES:
        fail(f"Package must contain 1–{MAX_FILES} files.")
    total_bytes = sum(item["bytes"] for item in files)
    if total_bytes > MAX_PACKAGE_BYTES:
        fail(f"Package exceeds {MAX_PACKAGE_BYTES} bytes.")
    if not any(item["kind"] == "ui" for item in files):
        fail("Package must include at least one .jui screen.")

    manifest = {
        "schemaVersion": 1,
        "packageId": args.package_id,
        "packageVersion": args.version,
        "revision": args.revision,
        "releaseTag": f"game-v{args.version}-r{args.revision}",
        "minRuntimeApi": args.runtime_api,
        "maxRuntimeApi": args.runtime_api,
        "entryScreen": args.entry_screen,
        "totalBytes": total_bytes,
        "files": files,
    }
    payload = (json.dumps(manifest, ensure_ascii=False, separators=(",", ":")) + "\n").encode("utf-8")

    if output.exists():
        shutil.rmtree(output)
    output.mkdir(parents=True)
    release_assets = output / "release-assets"
    release_assets.mkdir(parents=True)
    for item in files:
        relative = item["path"]
        source_file = source.joinpath(*PurePosixPath(relative).parts)
        destination = output.joinpath(*PurePosixPath(relative).parts)
        destination.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source_file, destination)
        shutil.copyfile(source_file, release_assets / item["assetName"])

    with tempfile.TemporaryDirectory(prefix="gtn2-package-sign-") as temp:
        payload_path = Path(temp) / "manifest.json"
        signature_path = Path(temp) / "manifest.sig"
        payload_path.write_bytes(payload)
        try:
            subprocess.run(
                ["openssl", "dgst", "-sha256", "-sign", str(private_key),
                 "-out", str(signature_path), str(payload_path)],
                check=True,
                capture_output=True,
                text=True,
            )
        except FileNotFoundError:
            fail("OpenSSL was not found. Install OpenSSL and retry.")
        except subprocess.CalledProcessError as error:
            fail(f"OpenSSL signing failed: {error.stderr.strip()}")

        envelope = {
            "payloadBase64": base64.b64encode(payload).decode("ascii"),
            "signatureBase64": base64.b64encode(signature_path.read_bytes()).decode("ascii"),
        }
        (output / "manifest.json").write_bytes(payload)
        (output / "signed_manifest.json").write_text(
            json.dumps(envelope, separators=(",", ":")) + "\n",
            encoding="utf-8",
        )

    print(f"Published package directory: {output}")
    print(f"Version: {args.version}.{args.revision}")
    print(f"Files: {len(files)}")
    print(f"Payload bytes: {total_bytes}")
    print(f"GitHub Release assets: {release_assets}")


if __name__ == "__main__":
    main()
