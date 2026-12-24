"""FastAPI server for ReelVault."""

from __future__ import annotations

import os
import shutil
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import BackgroundTasks, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field

from app.discovery import DiscoveryResponder
from app.extractor import (
    ExtractionError,
    UnsupportedUrlError,
    download_reel_media,
    extract_reel_metadata,
    get_ytdlp_version,
    is_ffmpeg_available,
    is_impersonation_available,
    is_js_runtime_available,
)


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncIterator[None]:
    # Set only by the PC server starter. A cloud server has no home network.
    http_port = os.environ.get("REELVAULT_DISCOVERY_HTTP_PORT")
    responder = DiscoveryResponder(int(http_port)) if http_port else None
    if responder:
        responder.start()
    yield
    if responder:
        responder.stop()


app = FastAPI(title="ReelVault API", version="1.0.0", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)


class ExtractRequest(BaseModel):
    url: str = Field(..., min_length=8)


class DownloadRequest(BaseModel):
    url: str = Field(..., min_length=8)
    max_height: int = Field(default=1080, ge=240, le=2160)
    audio_only: bool = Field(default=False)


@app.get("/health")
def health() -> dict:
    return {
        "status": "ok",
        "yt_dlp_version": get_ytdlp_version(),
        "ffmpeg_available": is_ffmpeg_available(),
        "impersonation_available": is_impersonation_available(),
        "js_runtime_available": is_js_runtime_available(),
    }


@app.post("/api/v1/extract")
def extract(req: ExtractRequest) -> dict:
    try:
        return extract_reel_metadata(req.url)
    except UnsupportedUrlError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except ExtractionError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc


@app.post("/api/v1/download")
def download(req: DownloadRequest, background_tasks: BackgroundTasks) -> FileResponse:
    try:
        work_dir, file_path, media_type = download_reel_media(
            req.url,
            max_height=req.max_height,
            audio_only=req.audio_only,
        )
    except UnsupportedUrlError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except ExtractionError as exc:
        raise HTTPException(status_code=422, detail=str(exc)) from exc

    background_tasks.add_task(_cleanup_dir, work_dir)
    filename = "reelvault_audio.mp3" if req.audio_only else "reelvault_video.mp4"
    return FileResponse(
        path=str(file_path),
        media_type=media_type,
        filename=filename,
    )


def _cleanup_dir(path: Path) -> None:
    shutil.rmtree(path, ignore_errors=True)
