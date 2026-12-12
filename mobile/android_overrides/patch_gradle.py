"""Patch Flutter's generated Android app/build.gradle(.kts) for lightweight arm64 APK."""

from __future__ import annotations

import pathlib
import re
import sys


def patch_kts(content: str) -> str:
    content = re.sub(
        r"minSdk\s*=\s*flutter\.minSdkVersion",
        "minSdk = 24",
        content,
    )
    return content


def patch_groovy(content: str) -> str:
    content = re.sub(
        r"minSdk\s*=?\s*flutter\.minSdkVersion",
        "minSdk = 24",
        content,
    )
    return content


def patch_android_app_gradle(app_dir: pathlib.Path) -> pathlib.Path:
    kts_path = app_dir / "build.gradle.kts"
    groovy_path = app_dir / "build.gradle"

    if kts_path.exists():
        updated = patch_kts(kts_path.read_text(encoding="utf-8"))
        kts_path.write_text(updated, encoding="utf-8")
        return kts_path

    if groovy_path.exists():
        updated = patch_groovy(groovy_path.read_text(encoding="utf-8"))
        groovy_path.write_text(updated, encoding="utf-8")
        return groovy_path

    raise FileNotFoundError(
        f"Neither build.gradle.kts nor build.gradle found in {app_dir}"
    )


if __name__ == "__main__":
    target_dir = (
        pathlib.Path(sys.argv[1])
        if len(sys.argv) > 1
        else pathlib.Path("android/app")
    )
    patched = patch_android_app_gradle(target_dir)
    print(f"Patched {patched} successfully.")
