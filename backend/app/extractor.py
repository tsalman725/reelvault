"""Reel metadata extraction and media downloading via yt-dlp + ffmpeg."""

from __future__ import annotations

import base64
import logging
import os
import pathlib
import re
import shutil
import tempfile
import time
from collections.abc import Callable
from typing import TypeVar
from urllib.parse import parse_qs, urljoin, urlparse

import yt_dlp
from yt_dlp.networking import Request
from yt_dlp.networking.impersonate import ImpersonateTarget

logger = logging.getLogger("uvicorn.error")
T = TypeVar("T")

ALLOWED_DOMAINS = (
    "facebook.com",
    "fb.watch",
    "fb.com",
    "instagram.com",
    "instagr.am",
    "youtube.com",
    "youtu.be",
    "x.com",
    "twitter.com",
)
INSTAGRAM_DOMAINS = ("instagram.com", "instagr.am")
INSTAGRAM_MEDIA_PATH = re.compile(r"/(p|tv|reels?)/(?!audio(?:/|$))([A-Za-z0-9_-]+)")

YOUTUBE_DOMAINS = ("youtube.com", "youtu.be")
YOUTUBE_VIDEO_PATH = re.compile(r"^/(?:shorts|live|embed)/([A-Za-z0-9_-]{11})(?:/|$)")
YOUTUBE_VIDEO_ID = re.compile(r"^[A-Za-z0-9_-]{11}$")
X_DOMAINS = ("x.com", "twitter.com")
X_POST_PATH = re.compile(
    r"^/(?:i/web|[^/]+)/status(?:es)?/(\d+)(?:/video/(\d+))?(?:/|$)"
)
# Longer videos would outlast the app's wait and strain a free server.
MAX_YOUTUBE_MINUTES = int(os.environ.get("MAX_YOUTUBE_MINUTES", "10"))
MAX_X_MINUTES = int(os.environ.get("MAX_X_MINUTES", "20"))

SOCKET_TIMEOUT_SECONDS = 15
RETRY_DELAYS_SECONDS = (1, 3)
# The app gives up on a preview after 60s, so never start a retry later than this.
RETRY_BUDGET_SECONDS = 25


class UnsupportedUrlError(ValueError):
    """Raised when the provided URL is not a supported link."""


class ExtractionError(RuntimeError):
    """Raised when yt-dlp cannot extract or download the requested Reel."""


def validate_reel_url(url: str) -> str:
    cleaned = url.strip()
    parsed = urlparse(cleaned)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise UnsupportedUrlError("Please provide a valid HTTP/HTTPS Reel URL.")

    if not _host_matches(parsed.hostname, ALLOWED_DOMAINS):
        raise UnsupportedUrlError(
            "Only Facebook, Instagram, X, and YouTube links are supported."
        )
    return cleaned


def _host_matches(host: str | None, domains: tuple[str, ...]) -> bool:
    host = (host or "").lower()
    return any(host == d or host.endswith(f".{d}") for d in domains)


def _canonical_instagram_url(url: str) -> str | None:
    """Return a plain instagram.com post URL, or None if the URL is not a post."""
    match = INSTAGRAM_MEDIA_PATH.search(urlparse(url).path)
    if not match:
        return None
    kind, shortcode = match.groups()
    kind = "reel" if kind == "reels" else kind
    return f"https://www.instagram.com/{kind}/{shortcode}/"


def _canonical_youtube_url(url: str) -> str:
    """Return a single-video URL. Playlists and channels are refused."""
    parsed = urlparse(url)
    video_id = ""
    if _host_matches(parsed.hostname, ("youtu.be",)):
        video_id = parsed.path.strip("/")
    elif parsed.path.rstrip("/") == "/watch":
        video_id = parse_qs(parsed.query).get("v", [""])[0]
    elif match := YOUTUBE_VIDEO_PATH.match(parsed.path):
        video_id = match.group(1)
    if not YOUTUBE_VIDEO_ID.match(video_id):
        raise UnsupportedUrlError(
            "Please paste a link to one YouTube video or Short, "
            "not a channel or playlist."
        )
    return f"https://www.youtube.com/watch?v={video_id}"


def _canonical_x_url(url: str) -> str:
    """Return a single-post URL. Profiles, broadcasts and Spaces are refused."""
    match = X_POST_PATH.match(urlparse(url).path)
    if not match:
        raise UnsupportedUrlError(
            "Please paste a link to one X post with a video, "
            "not a profile, broadcast or Space."
        )
    post_id, video_number = match.groups()
    suffix = f"/video/{video_number}" if video_number else ""
    return f"https://x.com/i/status/{post_id}{suffix}"


def normalize_reel_url(url: str) -> str:
    """Validate a link and turn each site's many link styles into one yt-dlp supports."""
    validated = validate_reel_url(url)
    parsed = urlparse(validated)
    if _host_matches(parsed.hostname, YOUTUBE_DOMAINS):
        return _canonical_youtube_url(validated)
    if _host_matches(parsed.hostname, X_DOMAINS):
        return _canonical_x_url(validated)
    if not _host_matches(parsed.hostname, INSTAGRAM_DOMAINS):
        return validated

    # /share/ links hold a share token rather than a post ID, so they must be resolved.
    if parsed.path.startswith("/share/"):
        return _run_with_retries(lambda: _resolve_instagram_share(validated))
    return _canonical_instagram_url(validated) or validated


def _resolve_instagram_share(url: str) -> str:
    with yt_dlp.YoutubeDL(_base_ydl_opts(None)) as ydl:
        extensions = {}
        if _can_impersonate(ydl):
            extensions["impersonate"] = ImpersonateTarget()
        response = ydl.urlopen(Request(url, extensions=extensions))
        try:
            final_url = response.url
        finally:
            response.close()

    parsed = urlparse(final_url)
    if parsed.path.startswith("/accounts/login"):
        # The login page keeps the post it was guarding in ?next=
        final_url = urljoin(final_url, parse_qs(parsed.query).get("next", [""])[0])

    resolved = None
    parsed = urlparse(final_url)
    is_share_link = parsed.path.startswith("/share/")
    if _host_matches(parsed.hostname, INSTAGRAM_DOMAINS) and not is_share_link:
        resolved = _canonical_instagram_url(final_url)
    if not resolved:
        raise ExtractionError(
            "Could not open this Instagram share link. In Instagram, use "
            "Share > Copy link on the Reel itself and try again."
        )
    return resolved


def _can_impersonate(ydl: yt_dlp.YoutubeDL) -> bool:
    return ydl._impersonate_target_available(ImpersonateTarget())


def is_impersonation_available() -> bool:
    """Whether yt-dlp can look like a real browser (needs a supported curl_cffi)."""
    with yt_dlp.YoutubeDL({"quiet": True}) as ydl:
        return _can_impersonate(ydl)


def is_js_runtime_available() -> bool:
    """Whether yt-dlp has the JavaScript runtime it needs for full YouTube support."""
    return shutil.which("deno") is not None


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
    # Do not set a User-Agent here: it would override the one that browser
    # impersonation picks to match its TLS fingerprint.
    opts: dict = {
        "quiet": True,
        "no_warnings": True,
        "noprogress": True,
        "noplaylist": True,
        # A post can hold several videos. The app saves one file, so use the first.
        "playlist_items": "1",
        "geo_bypass": True,
        "socket_timeout": SOCKET_TIMEOUT_SECONDS,
        "match_filter": _reject_unsuitable_video,
    }
    if cookie_file:
        opts["cookiefile"] = cookie_file
    return opts


def _reject_unsuitable_video(info: dict, *, incomplete: bool = False) -> None:
    """yt-dlp calls this before downloading, so oversized videos cost nothing."""
    site = str(info.get("extractor_key") or "").lower()
    if site.startswith("youtube"):
        name, max_minutes = "YouTube", MAX_YOUTUBE_MINUTES
    elif site.startswith("twitter"):
        name, max_minutes = "X", MAX_X_MINUTES
    else:
        return

    # Broadcasts and Spaces can last hours, and X does not report their length.
    is_broadcast = site in ("twitterbroadcast", "twitterspaces")
    if is_broadcast or info.get("live_status") in ("is_live", "is_upcoming", "post_live"):
        raise ExtractionError(f"{name} live streams and broadcasts cannot be downloaded.")
    if (info.get("duration") or 0) > max_minutes * 60:
        raise ExtractionError(
            f"This video is too long. {name} videos can be up to {max_minutes} minutes."
        )


def _run_with_retries(action: Callable[[], T]) -> T:
    """Run action, retrying only failures that are likely to be temporary."""
    started = time.monotonic()
    for delay in (*RETRY_DELAYS_SECONDS, None):
        try:
            return action()
        except ExtractionError:
            raise
        except Exception as exc:
            raw = str(exc)
            elapsed = time.monotonic() - started
            can_retry = delay is not None and elapsed + delay <= RETRY_BUDGET_SECONDS
            if not (can_retry and _is_transient_error(raw)):
                logger.warning("Reel request failed: %s", raw)
                raise ExtractionError(_friendly_error(raw)) from exc
            time.sleep(delay)
    raise AssertionError("unreachable")


def _short_side(width: int, height: int) -> int:
    """The "1080p" in a label is the shorter side: a Full HD vertical Reel is 1080x1920."""
    return min(width, height) if width and height else height


def extract_reel_metadata(url: str) -> dict:
    source_url = normalize_reel_url(url)
    with tempfile.TemporaryDirectory(prefix="reelvault_meta_") as tmp:
        cookie_file = _maybe_write_cookies_file(pathlib.Path(tmp))
        opts = _base_ydl_opts(cookie_file)
        opts["skip_download"] = True

        def fetch_info() -> dict | None:
            with yt_dlp.YoutubeDL(opts) as ydl:
                return ydl.extract_info(source_url, download=False)

        info = _run_with_retries(fetch_info)
        if info and info.get("_type") == "playlist":
            info = next(iter(info.get("entries") or []), None)

        if not info:
            raise ExtractionError("Could not read metadata for this Reel.")

        best_height = int(info.get("height") or 0)
        best_width = int(info.get("width") or 0)

        best_quality = 0
        for fmt in info.get("formats") or []:
            if (fmt.get("vcodec") or "none") == "none":
                continue
            w = int(fmt.get("width") or 0)
            h = int(fmt.get("height") or 0)
            quality = _short_side(w, h)
            if best_quality < quality <= 1080:
                best_quality, best_width, best_height = quality, w, h

        title = (info.get("title") or info.get("description") or "Untitled Reel").strip()
        if len(title) > 95:
            title = title[:92].rstrip() + "..."
        uploader = (
            info.get("uploader") or info.get("channel") or "Unknown Creator"
        ).strip()
        platform = str(info.get("extractor_key") or source_url)

        return {
            "id": str(info.get("id") or "reel"),
            "platform": platform,
            "title": title,
            "uploader": uploader,
            "durationSeconds": int(float(info.get("duration") or 0)),
            "thumbnailUrl": info.get("thumbnail") or "",
            "width": best_width,
            "height": best_height,
            "qualityLabel": format_quality_label(
                _short_side(best_width, best_height)
            ),
            "sourceUrl": source_url,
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
    source_url = normalize_reel_url(url)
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
        opts["format"] = "bv*+ba/b/bv*"
        # "res" compares the shorter side, so vertical Reels keep their full quality.
        opts["format_sort"] = [f"res:{max_height}", "vcodec:h264", "ext:mp4:m4a"]
        opts["merge_output_format"] = "mp4"
        media_type = "video/mp4"

    def fetch_media() -> None:
        with yt_dlp.YoutubeDL(opts) as ydl:
            ydl.download([source_url])

    try:
        _run_with_retries(fetch_media)
    except ExtractionError:
        shutil.rmtree(work_dir, ignore_errors=True)
        raise

    files = [
        p
        for p in work_dir.iterdir()
        if p.is_file() and p.name.startswith("reel.") and not p.name.endswith(".part")
    ]
    if not files:
        shutil.rmtree(work_dir, ignore_errors=True)
        raise ExtractionError("Download completed, but no output media file was created.")

    return work_dir, files[0], media_type


def _is_transient_error(raw: str) -> bool:
    """Network drops and server hiccups. Rate limits are excluded: retrying prolongs them."""
    lower = raw.lower()
    return any(
        marker in lower
        for marker in (
            "timed out",
            "timeout",
            "failed to connect",
            "could not connect",
            "connection reset",
            "connection refused",
            "connection aborted",
            "remote end closed",
            "temporary failure in name resolution",
            "http error 500",
            "http error 502",
            "http error 503",
            "http error 504",
        )
    )


# Checked in order: yt-dlp's rate-limit text also mentions the login page.
_ERROR_MESSAGES: tuple[tuple[tuple[str, ...], str], ...] = (
    (
        (
            "rate-limit",
            "rate limit",
            "http error 429",
            "too many requests",
            "guest token",
        ),
        "The platform is temporarily blocking the server. "
        "Wait a few minutes and try again.",
    ),
    (
        (
            "not a bot",
            "failed to extract any player response",
            "ip is likely being blocked",
        ),
        "YouTube is blocking this server, which is common for cloud servers. "
        "Use the YouTube server on your PC instead (Settings > YouTube).",
    ),
    (
        ("confirm your age",),
        "This video is age-restricted and needs a login, so it cannot be downloaded.",
    ),
    (
        ("empty media response",),
        "Instagram did not share this Reel with the server. It may need a login, "
        "be deleted, or be blocked for now. If it opens in a private browser tab, "
        "try again later.",
    ),
    (
        (
            "http error 404",
            "http error 410",
            "not available",
            "been removed",
            "video unavailable",
            "video is unavailable",
            "tweet is unavailable",
        ),
        "This video is unavailable. It may have been deleted or the link is wrong.",
    ),
    (
        (
            "registered users",
            "log in",
            "login",
            "private",
            "restricted video",
            "requires authentication",
            "not authorized to view",
        ),
        "This video needs a login (private, followers-only or age-restricted), "
        "so it cannot be downloaded.",
    ),
    (
        ("unsupported url",),
        "Unsupported link. Please paste a Facebook, Instagram, X, or YouTube link.",
    ),
    (
        ("no video in this post", "no video could be found", "no video formats"),
        "There is no video in this post.",
    ),
    (
        ("unable to obtain file audio codec",),
        "This video has no audio track to save.",
    ),
)


def _friendly_error(raw: str) -> str:
    lower = raw.lower()
    for markers, message in _ERROR_MESSAGES:
        if any(marker in lower for marker in markers):
            return message
    if _is_transient_error(raw):
        return "The server could not reach the platform. Please try again."
    return "Could not process this video. Please try again later."
