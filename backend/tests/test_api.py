"""Automated tests for the ReelVault FastAPI backend."""

from __future__ import annotations

from unittest.mock import patch

from fastapi.testclient import TestClient

from app.main import app

client = TestClient(app)


def test_health_endpoint() -> None:
    resp = client.get("/health")
    assert resp.status_code == 200
    body = resp.json()
    assert body["status"] == "ok"
    assert "yt_dlp_version" in body
    assert isinstance(body["ffmpeg_available"], bool)


def test_extract_rejects_unsupported_host() -> None:
    resp = client.post("/api/v1/extract", json={"url": "https://example.com/video/123"})
    assert resp.status_code == 400
    assert "links are supported" in resp.json()["detail"]


def test_extract_accepts_facebook_and_instagram_stories() -> None:
    for sample_url in (
        "https://www.facebook.com/reel/1234567890",
        "https://www.instagram.com/stories/creator/1234567890/",
    ):
        fake_meta = {
            "id": "demo",
            "platform": "Facebook" if "facebook" in sample_url else "Instagram",
            "title": "Demo Clip",
            "uploader": "creator",
            "durationSeconds": 15,
            "thumbnailUrl": "",
            "width": 1080,
            "height": 1920,
            "qualityLabel": "1080p Full HD",
            "sourceUrl": sample_url,
        }
        with patch("app.main.extract_reel_metadata", return_value=fake_meta):
            resp = client.post("/api/v1/extract", json={"url": sample_url})
        assert resp.status_code == 200


def test_extract_returns_metadata_for_valid_reel() -> None:
    fake_meta = {
        "id": "reel123",
        "platform": "Instagram",
        "title": "Sample Reel",
        "uploader": "creator",
        "durationSeconds": 25,
        "thumbnailUrl": "https://cdn.example.com/thumb.jpg",
        "width": 1080,
        "height": 1920,
        "qualityLabel": "1080p Full HD",
        "sourceUrl": "https://www.instagram.com/reel/reel123/",
    }
    with patch("app.main.extract_reel_metadata", return_value=fake_meta):
        resp = client.post(
            "/api/v1/extract",
            json={"url": "https://www.instagram.com/reel/reel123/"},
        )
    assert resp.status_code == 200
    assert resp.json()["qualityLabel"] == "1080p Full HD"
