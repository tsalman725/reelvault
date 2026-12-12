"""Patch Flutter's generated Android app/build.gradle(.kts) for youtubedl-android.

Supports both Kotlin DSL (build.gradle.kts, Flutter 3.29+) and Groovy (build.gradle).
Idempotent: running it more than once produces the same result.
"""

from __future__ import annotations

import pathlib
import re
import sys

YTDLP_VERSION = "0.18.1"
YTDLP_LIB = f"io.github.junkfood02.youtubedl-android:library:{YTDLP_VERSION}"
YTDLP_FFMPEG = f"io.github.junkfood02.youtubedl-android:ffmpeg:{YTDLP_VERSION}"


def patch_kts(content: str) -> str:
    # 1. Ensure minSdk is at least 24 and bundle only arm64-v8a native libs
    content = re.sub(
        r"minSdk\s*=\s*flutter\.minSdkVersion",
        "minSdk = 24",
        content,
    )
    if "abiFilters" not in content:
        ndk_block = (
            "\n        ndk {\n"
            '            abiFilters += listOf("arm64-v8a")\n'
            "        }"
        )
        content = re.sub(
            r"(minSdk\s*=\s*\d+)",
            r"\1" + ndk_block,
            content,
            count=1,
        )

    # 2. Enable legacy JNI packaging, preserve .zip.so archives, and exclude non-arm64 ABIs
    if "useLegacyPackaging" not in content:
        packaging_block = (
            "\n    packaging {\n"
            "        jniLibs {\n"
            "            useLegacyPackaging = true\n"
            '            keepDebugSymbols += "**/*.zip.so"\n'
            '            excludes += listOf("lib/armeabi-v7a/**", "lib/x86/**", "lib/x86_64/**")\n'
            "        }\n"
            "    }"
        )
        content = re.sub(
            r"(android\s*\{)",
            r"\1" + packaging_block,
            content,
            count=1,
        )

    # 3. Disable R8 shrinking/minification in release so youtubedl-android reflection classes aren't stripped
    if "isMinifyEnabled" not in content:
        content = re.sub(
            r"(release\s*\{)",
            r"\1\n            isMinifyEnabled = false\n            isShrinkResources = false",
            content,
            count=1,
        )

    # 4. Add youtubedl-android dependencies if missing
    if YTDLP_LIB not in content:
        dep_block = (
            "\ndependencies {\n"
            f'    implementation("{YTDLP_LIB}")\n'
            f'    implementation("{YTDLP_FFMPEG}")\n'
            "}\n"
        )
        if re.search(r"dependencies\s*\{", content):
            content = re.sub(
                r"(dependencies\s*\{)",
                r"\1\n"
                f'    implementation("{YTDLP_LIB}")\n'
                f'    implementation("{YTDLP_FFMPEG}")',
                content,
                count=1,
            )
        else:
            content = content.rstrip() + "\n" + dep_block

    return content


def patch_groovy(content: str) -> str:
    # 1. Ensure minSdk is at least 24 and bundle only arm64-v8a native libs
    content = re.sub(
        r"minSdk\s*=?\s*flutter\.minSdkVersion",
        "minSdk = 24",
        content,
    )
    if "abiFilters" not in content:
        ndk_block = (
            "\n        ndk {\n"
            "            abiFilters 'arm64-v8a'\n"
            "        }"
        )
        content = re.sub(
            r"(minSdk\s*=?\s*\d+)",
            r"\1" + ndk_block,
            content,
            count=1,
        )

    # 2. Enable legacy JNI packaging, preserve .zip.so archives, and exclude non-arm64 ABIs
    if "useLegacyPackaging" not in content:
        packaging_block = (
            "\n    packagingOptions {\n"
            "        jniLibs {\n"
            "            useLegacyPackaging = true\n"
            "            keepDebugSymbols += '**/*.zip.so'\n"
            "            excludes += ['lib/armeabi-v7a/**', 'lib/x86/**', 'lib/x86_64/**']\n"
            "        }\n"
            "    }"
        )
        content = re.sub(
            r"(android\s*\{)",
            r"\1" + packaging_block,
            content,
            count=1,
        )

    # 3. Disable R8 shrinking/minification in release so youtubedl-android reflection classes aren't stripped
    if "minifyEnabled" not in content:
        content = re.sub(
            r"(release\s*\{)",
            r"\1\n            minifyEnabled false\n            shrinkResources false",
            content,
            count=1,
        )

    # 4. Add youtubedl-android dependencies if missing
    if YTDLP_LIB not in content:
        dep_block = (
            "\ndependencies {\n"
            f"    implementation '{YTDLP_LIB}'\n"
            f"    implementation '{YTDLP_FFMPEG}'\n"
            "}\n"
        )
        if re.search(r"dependencies\s*\{", content):
            content = re.sub(
                r"(dependencies\s*\{)",
                r"\1\n"
                f"    implementation '{YTDLP_LIB}'\n"
                f"    implementation '{YTDLP_FFMPEG}'",
                content,
                count=1,
            )
        else:
            content = content.rstrip() + "\n" + dep_block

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
