"""Patch Flutter's generated Android app/build.gradle(.kts) for lightweight arm64 APK."""

from __future__ import annotations

import os
import pathlib
import re
import sys


DEBUG_SIGNING = 'signingConfig = signingConfigs.getByName("debug")'
RELEASE_SIGNING = (
    'signingConfig = signingConfigs.findByName("reelvault") '
    '?: signingConfigs.getByName("debug")'
)
# Values come from the environment so that no secret is written to a file.
SIGNING_CONFIGS = """    signingConfigs {
        System.getenv("REELVAULT_KEYSTORE_PATH")?.let { keystorePath ->
            create("reelvault") {
                storeFile = file(keystorePath)
                storeType = "pkcs12"
                storePassword = System.getenv("REELVAULT_KEYSTORE_PASSWORD")
                keyAlias = "reelvault"
                keyPassword = System.getenv("REELVAULT_KEYSTORE_PASSWORD")
            }
        }
    }
"""
# Some packages bring files for every processor type, which only waste space.
SINGLE_ABI = """
    packaging {
        jniLibs {
            val abi = System.getenv("REELVAULT_ABI") ?: "arm64-v8a"
            excludes += listOf("armeabi-v7a", "arm64-v8a", "x86", "x86_64")
                .filter { it != abi }
                .map { "lib/$it/**" }
        }
    }

"""


def patch_kts(content: str) -> str:
    content = re.sub(
        r"minSdk\s*=\s*flutter\.minSdkVersion",
        "minSdk = 24",
        content,
    )
    # From target 37, Android blocks access to the PC server until the app asks for
    # the ACCESS_LOCAL_NETWORK permission. Add that request before raising this.
    content, target_count = re.subn(
        r"targetSdk\s*=\s*flutter\.targetSdkVersion",
        "targetSdk = 36",
        content,
    )
    if target_count != 1 or content.count(DEBUG_SIGNING) != 1 or content.count("    buildTypes {") != 1:
        raise ValueError(
            "Flutter's build.gradle.kts template changed; update this patch."
        )
    content = content.replace(
        "    buildTypes {", SIGNING_CONFIGS + SINGLE_ABI + "    buildTypes {"
    )
    return content.replace(DEBUG_SIGNING, RELEASE_SIGNING)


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
        if os.environ.get("REELVAULT_KEYSTORE_PATH"):
            raise ValueError("Permanent signing needs Flutter's build.gradle.kts template.")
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
