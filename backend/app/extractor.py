"""Reel metadata extraction and media downloading via yt-dlp + ffmpeg."""

from __future__ import annotations

import base64
import os
import pathlib
import shutil
import tempfile
from urllib.parse import urlparse

import yt_dlp

ALLOWED_DOMAINS = (
    "facebook.com",
    "fb.watch",
    "fb.com",
    "instagram.com",
    "instagr.am",
    "youtube.com",
    "youtu.be",
)


class UnsupportedUrlError(ValueError):
    """Raised when the provided URL is not a supported Facebook/Instagram link."""


class ExtractionError(RuntimeError):
    """Raised when yt-dlp cannot extract or download the requested Reel."""


def validate_reel_url(url: str) -> str:
    cleaned = url.strip()
    parsed = urlparse(cleaned)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise UnsupportedUrlError("Please provide a valid HTTP/HTTPS Reel URL.")

    host = parsed.hostname.lower() if parsed.hostname else ""
    if not any(host == d or host.endswith(f".{d}") for d in ALLOWED_DOMAINS):
        raise UnsupportedUrlError(
            "Only Facebook Reels, Instagram Reels/Stories, and YouTube Shorts links are supported."
        )
    return cleaned


def is_ffmpeg_available() -> bool:
    return shutil.which("ffmpeg") is not None


def get_ytdlp_version() -> str:
    return getattr(yt_dlp.version, "__version__", "unknown")


def format_quality_label(height: int) -> str:
    if height >= 1080:
        return "1080p Full HD"
    if height >= 720:
        return "720p HD"
    if height >= 480:
        return f"{height}p SD"
    if height > 0:
        return f"{height}p"
    return "Best up to 1080p"


def _maybe_write_cookies_file(work_dir: pathlib.Path) -> str | None:
    """Optional server-side cookies via IG_COOKIES_B64 env var (base64 Netscape cookies)."""
    encoded = os.environ.get("IG_COOKIES_B64", "").strip()
    if not encoded:
        return None
    try:
        raw = base64.b64decode(encoded)
        cookie_path = work_dir / "cookies.txt"
        cookie_path.write_bytes(raw)
        return str(cookie_path)
    except Exception:
        return None


def _base_ydl_opts(cookie_file: str | None) -> dict:
    opts: dict = {
        "quiet": True,
        "no_warnings": True,
        "noplaylist": True,
        "geo_bypass": True,
        "http_headers": {
            "User-Agent": (
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                "AppleWebKit/537.36 (KHTML, like Gecko) "
                "Chrome/125.0.0.0 Safari/537.36"
            ),
            "Accept-Language": "en-US,en;q=0.9",
        },
    }
    if cookie_file:
        opts["cookiefile"] = cookie_file
    return opts


def extract_reel_metadata(url: str) -> dict:
    validated = validate_reel_url(url)
    with tempfile.TemporaryDirectory(prefix="reelvault_meta_") as tmp:
        cookie_file = _maybe_write_cookies_file(pathlib.Path(tmp))
        opts = _base_ydl_opts(cookie_file)
        opts["skip_download"] = True

        try:
            with yt_dlp.YoutubeDL(opts) as ydl:
                info = ydl.extract_info(validated, download=False)
        except Exception as exc:
            raise ExtractionError(_friendly_error(str(exc))) from exc

        if not info:
            raise ExtractionError("Could not read metadata for this Reel.")

        best_height = int(info.get("height") or 0)
        best_width = int(info.get("width") or 0)

        formats = info.get("formats") or []
        max_under_1080 = 0
        matching_width = 0
        for fmt in formats:
            if (fmt.get("vcodec") or "none") == "none":
                continue
            h = int(fmt.get("height") or 0)
            w = int(fmt.get("width") or 0)
            if 0 < h <= 1080 and h > max_under_1080:
                max_under_1080 = h
                matching_width = w
        if max_under_1080 > 0:
            best_height = max_under_1080
            best_width = matching_width

        title = (info.get("title") or info.get("description") or "Untitled Reel").strip()
        if len(title) > 95:
            title = title[:92].rstrip() + "..."
        uploader = (
            info.get("uploader") or info.get("channel") or "Unknown Creator"
        ).strip()
        platform = str(info.get("extractor_key") or validated)

        return {
            "id": str(info.get("id") or "reel"),
            "platform": platform,
            "title": title,
            "uploader": uploader,
            "durationSeconds": int(float(info.get("duration") or 0)),
            "thumbnailUrl": info.get("thumbnail") or "",
            "width": best_width,
            "height": best_height,
            "qualityLabel": format_quality_label(best_height),
            "sourceUrl": validated,
        }


def download_reel_media(
    url: str,
    *,
    max_height: int = 1080,
    audio_only: bool = False,
) -> tuple[pathlib.Path, pathlib.Path, str]:
    """Downloads video (MP4) or audio-only (MP3) into a temp dir.

    Returns (temp_dir_path, file_path, media_type). Caller must clean up temp_dir_path.
    """
    validated = validate_reel_url(url)
    work_dir = pathlib.Path(tempfile.mkdtemp(prefix="reelvault_dl_"))
    cookie_file = _maybe_write_cookies_file(work_dir)
    opts = _base_ydl_opts(cookie_file)
    opts["outtmpl"] = str(work_dir / "reel.%(ext)s")

    if audio_only:
        opts["format"] = "bestaudio/best"
        opts["postprocessors"] = [
            {
                "key": "FFmpegExtractAudio",
                "preferredcodec": "mp3",
                "preferredquality": "0",
            }
        ]
        media_type = "audio/mpeg"
    else:
        opts["format"] = (
            f"bv*[height<={max_height}][ext=mp4]+ba[ext=m4a]/"
            f"b[height<={max_height}][ext=mp4]/"
            f"bv*[height<={max_height}]+ba/"
            f"b[height<={max_height}]/best"
        )
        opts["merge_output_format"] = "mp4"
        media_type = "video/mp4"

    try:
        with yt_dlp.YoutubeDL(opts) as ydl:
            ydl.download([validated])
    except Exception as exc:
        shutil.rmtree(work_dir, ignore_errors=True)
        raise ExtractionError(_friendly_error(str(exc))) from exc

    files = [
        p
        for p in work_dir.iterdir()
        if p.is_file() and p.name.startswith("reel.") and not p.name.endswith(".part")
    ]
    if not files:
        shutil.rmtree(work_dir, ignore_errors=True)
        raise ExtractionError("Download completed, but no output media file was created.")

    return work_dir, files[0], media_type


def _friendly_error(raw: str) -> str:
    lower = raw.lower()
    if "rate-limit" in lower or "login required" in lower or "private" in lower:
        return (
            "Platform restricted access for this Reel (private or temporary rate limit). "
            "Make sure the Reel is public."
        )
    if "unsupported url" in lower:
        return "Unsupported link. Please paste a Facebook, Instagram, or YouTube Shorts URL."
    lines = [line.strip() for line in raw.splitlines() if line.strip()]
    return lines[-1] if lines else "Failed to process Reel."
