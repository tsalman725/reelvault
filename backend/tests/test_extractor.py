"""Offline tests for link handling, retries, errors, and quality selection."""

from __future__ import annotations

from unittest.mock import MagicMock, patch

import pytest
import yt_dlp

from app import extractor
from app.extractor import ExtractionError, UnsupportedUrlError


@pytest.fixture(autouse=True)
def no_sleep():
    with patch("app.extractor.time.sleep") as sleep:
        yield sleep


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("https://www.instagram.com/reel/AbC-1_x/?igsh=abc", "https://www.instagram.com/reel/AbC-1_x/"),
        ("https://www.instagram.com/reels/AbC/", "https://www.instagram.com/reel/AbC/"),
        ("https://www.instagram.com/some.user/reel/AbC/", "https://www.instagram.com/reel/AbC/"),
        ("https://m.instagram.com/p/AbC", "https://www.instagram.com/p/AbC/"),
        ("https://instagr.am/reel/AbC/", "https://www.instagram.com/reel/AbC/"),
        ("https://www.instagram.com/stories/user/123/", "https://www.instagram.com/stories/user/123/"),
        ("https://www.instagram.com/reels/audio/123/", "https://www.instagram.com/reels/audio/123/"),
        ("https://www.facebook.com/reel/123?x=1", "https://www.facebook.com/reel/123?x=1"),
        ("https://youtube.com/shorts/aqz-KE-bpKQ?feature=share", "https://www.youtube.com/watch?v=aqz-KE-bpKQ"),
        ("https://youtu.be/aqz-KE-bpKQ?si=abc", "https://www.youtube.com/watch?v=aqz-KE-bpKQ"),
        ("https://x.com/user/status/123?s=20", "https://x.com/i/status/123"),
        ("https://twitter.com/user/status/123/video/2", "https://x.com/i/status/123/video/2"),
        ("https://mobile.twitter.com/user/status/123/photo/1", "https://x.com/i/status/123"),
        ("https://twitter.com/i/web/status/123", "https://x.com/i/status/123"),
        ("https://m.youtube.com/watch?v=aqz-KE-bpKQ&list=PL1", "https://www.youtube.com/watch?v=aqz-KE-bpKQ"),
    ],
)
def test_normalize_reel_url(raw: str, expected: str) -> None:
    assert extractor.normalize_reel_url(raw) == expected


@pytest.mark.parametrize(
    "url", ["https://notinstagram.com/reel/AbC/", "https://netflix.com/user/status/123"]
)
def test_normalize_rejects_lookalike_host(url: str) -> None:
    with pytest.raises(UnsupportedUrlError):
        extractor.normalize_reel_url(url)


@pytest.mark.parametrize(
    "path", ["user", "i/broadcasts/1abc", "i/spaces/1abcdefghijkl", "user/status/abc"]
)
def test_x_links_that_are_not_posts_are_refused(path: str) -> None:
    with pytest.raises(UnsupportedUrlError, match="one X post"):
        extractor.normalize_reel_url(f"https://x.com/{path}")


@pytest.mark.parametrize(
    "url",
    [
        "https://www.youtube.com/@channel",
        "https://www.youtube.com/playlist?list=PL123",
        "https://www.youtube.com/watch",
        "https://youtu.be/",
    ],
)
def test_youtube_channels_and_playlists_are_refused(url: str) -> None:
    with pytest.raises(UnsupportedUrlError, match="one YouTube video"):
        extractor.normalize_reel_url(url)


def _preview(url: str, info: dict) -> dict:
    def fake_extract(ydl, url, download):
        return ydl.process_ie_result(info, download=download)

    with patch.object(yt_dlp.YoutubeDL, "extract_info", fake_extract):
        return extractor.extract_reel_metadata(url)


def _youtube_preview(**fields) -> dict:
    info = {**_info((1920, 1080)), "extractor": "youtube", "extractor_key": "Youtube", **fields}
    return _preview("https://youtu.be/aqz-KE-bpKQ", info)


def _x_video(**fields) -> dict:
    return {**_info((720, 1280)), "extractor": "twitter", "extractor_key": "Twitter", **fields}


def test_youtube_video_within_limit_is_accepted() -> None:
    meta = _youtube_preview(duration=600)
    assert (meta["platform"], meta["qualityLabel"]) == ("Youtube", "1080p Full HD")


@pytest.mark.parametrize(
    ("fields", "expected"),
    [({"duration": 601}, "too long"), ({"live_status": "is_live"}, "live streams")],
)
def test_long_and_live_youtube_videos_are_refused(fields: dict, expected: str) -> None:
    with pytest.raises(ExtractionError, match=expected):
        _youtube_preview(**fields)


@pytest.mark.parametrize(
    ("fields", "expected"),
    [
        ({"duration": 1201}, "X videos can be up to 20 minutes"),
        ({"extractor_key": "TwitterBroadcast"}, "broadcasts"),
    ],
)
def test_long_x_videos_and_broadcasts_are_refused(fields: dict, expected: str) -> None:
    with pytest.raises(ExtractionError, match=expected):
        _preview("https://x.com/user/status/123", _x_video(**fields))


def test_post_with_several_videos_uses_the_first() -> None:
    post = {
        "_type": "playlist",
        "id": "123",
        "extractor": "twitter",
        "extractor_key": "Twitter",
        "entries": [_x_video(id="first"), _x_video(id="second")],
    }
    meta = _preview("https://x.com/user/status/123", post)
    assert (meta["id"], meta["qualityLabel"]) == ("first", "720p HD")


def _resolve_share(final_url: str) -> str:
    with patch.object(yt_dlp.YoutubeDL, "urlopen", return_value=MagicMock(url=final_url)):
        return extractor.normalize_reel_url("https://www.instagram.com/share/reel/TOKEN")


@pytest.mark.parametrize(
    "final_url",
    [
        "https://www.instagram.com/reel/AbC/?igsh=1",
        "https://www.instagram.com/accounts/login/?next=%2Freel%2FAbC%2F",
        "https://www.instagram.com/accounts/login/?next=https%3A%2F%2Fwww.instagram.com%2Freel%2FAbC%2F",
    ],
)
def test_share_link_resolves_to_reel(final_url: str) -> None:
    assert _resolve_share(final_url) == "https://www.instagram.com/reel/AbC/"


@pytest.mark.parametrize(
    "final_url",
    [
        "https://www.instagram.com/share/reel/TOKEN",
        "https://www.instagram.com/accounts/login/",
        "https://example.com/reel/AbC/",
        "https://www.instagram.com/accounts/login/?next=https%3A%2F%2Fexample.com%2Freel%2FAbC%2F",
    ],
)
def test_share_link_that_does_not_resolve_is_reported(final_url: str) -> None:
    with pytest.raises(ExtractionError, match="share link"):
        _resolve_share(final_url)


def test_temporary_failure_is_retried() -> None:
    action = MagicMock(side_effect=[Exception("Read timed out"), "ok"])
    assert extractor._run_with_retries(action) == "ok"
    assert action.call_count == 2


def test_retries_are_limited() -> None:
    action = MagicMock(side_effect=Exception("HTTP Error 503"))
    with pytest.raises(ExtractionError, match="could not reach"):
        extractor._run_with_retries(action)
    assert action.call_count == 1 + len(extractor.RETRY_DELAYS_SECONDS)


def test_no_retry_once_the_time_budget_is_spent() -> None:
    action = MagicMock(side_effect=Exception("Read timed out"))
    with patch("app.extractor.time.monotonic", side_effect=[0, 25]):
        with pytest.raises(ExtractionError):
            extractor._run_with_retries(action)
    assert action.call_count == 1


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        ("redirected to the login page. You have exceeded the rate-limit", "temporarily blocking"),
        ("Sign in to confirm you\u2019re not a bot. Use --cookies", "YouTube is blocking"),
        ("[youtube] abc: Failed to extract any player response", "YouTube is blocking"),
        ("Sign in to confirm your age", "age-restricted"),
        ("[youtube] abc: Video unavailable", "unavailable"),
        ("HTTP Error 429: Too Many Requests", "temporarily blocking"),
        ("Instagram sent an empty media response. accessible without being logged-in", "did not share"),
        ("only available for registered users who follow this account", "needs a login"),
        ("You need to log in to access this content", "needs a login"),
        ("HTTP Error 404: Not Found", "unavailable"),
        ("There is no video in this post", "no video"),
        ("[twitter] 1: No video could be found in this tweet", "no video"),
        ("[twitter] 1: NSFW tweet requires authentication", "needs a login"),
        ("[twitter] 1: Requested tweet is unavailable", "unavailable"),
        ("Could not retrieve guest token", "temporarily blocking"),
        ("some new yt-dlp failure", "Could not process"),
    ],
)
def test_permanent_errors_are_clear_and_not_retried(raw: str, expected: str) -> None:
    action = MagicMock(side_effect=Exception(raw))
    with pytest.raises(ExtractionError, match=expected):
        extractor._run_with_retries(action)
    assert action.call_count == 1


def _video(width: int, height: int) -> dict:
    return {
        "format_id": f"{width}x{height}",
        "url": f"https://cdn.example.com/{width}.mp4",
        "ext": "mp4",
        "width": width,
        "height": height,
        "vcodec": "avc1.64001F",
        "acodec": "none",
    }


def _info(*sizes: tuple[int, int]) -> dict:
    audio = {
        "format_id": "audio",
        "url": "https://cdn.example.com/a.m4a",
        "ext": "m4a",
        "vcodec": "none",
        "acodec": "mp4a.40.2",
    }
    return {
        "id": "AbC",
        "title": "Demo",
        "extractor": "Instagram",
        "extractor_key": "Instagram",
        "formats": [audio, *(_video(w, h) for w, h in sizes)],
    }


@pytest.mark.parametrize(
    ("sizes", "max_height", "expected"),
    [
        (((480, 854), (720, 1280), (1080, 1920)), 1080, "1080x1920"),
        (((480, 854), (720, 1280), (1080, 1920)), 720, "720x1280"),
        (((480, 854), (720, 1280), (1080, 1920)), 480, "480x854"),
        (((854, 480), (1920, 1080), (3840, 2160)), 1080, "1920x1080"),
    ],
)
def test_download_picks_quality_by_short_side(sizes, max_height, expected) -> None:
    picked = []

    def fake_download(ydl, urls):
        result = ydl.process_ie_result(_info(*sizes), download=False)
        picked.extend(f["format_id"] for f in result["requested_formats"])
        with open(ydl.params["outtmpl"]["default"] % {"ext": "mp4"}, "wb") as out:
            out.write(b"x")

    with patch.object(yt_dlp.YoutubeDL, "download", fake_download):
        work_dir, _, _ = extractor.download_reel_media(
            "https://www.instagram.com/reel/AbC/", max_height=max_height
        )
    extractor.shutil.rmtree(work_dir)
    assert picked == [expected, "audio"]


def test_preview_reports_vertical_full_hd() -> None:
    info = _info((480, 854), (1080, 1920))
    with patch.object(yt_dlp.YoutubeDL, "extract_info", return_value=info):
        meta = extractor.extract_reel_metadata("https://instagr.am/reel/AbC/?igsh=1")
    assert (meta["width"], meta["height"]) == (1080, 1920)
    assert meta["qualityLabel"] == "1080p Full HD"
    assert meta["sourceUrl"] == "https://www.instagram.com/reel/AbC/"


def test_impersonation_is_installed_and_user_agent_not_overridden() -> None:
    assert extractor.is_impersonation_available()
    assert "http_headers" not in extractor._base_ydl_opts(None)
