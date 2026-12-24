FROM python:3.12-slim

RUN apt-get update && \
    apt-get install -y --no-install-recommends ffmpeg ca-certificates && \
    rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir --upgrade pip && \
    pip install --no-cache-dir -r requirements.txt

COPY app ./app

ENV PORT=8000
EXPOSE 8000

# Instagram changes often, so pick up the newest yt-dlp on every start.
# If PyPI is unreachable, start with the version baked into the image.
CMD ["sh", "-c", "pip install --no-cache-dir --quiet --disable-pip-version-check --root-user-action=ignore --timeout 5 --retries 1 -U 'yt-dlp[default,curl-cffi,deno]' || echo 'yt-dlp update skipped'; exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8000}"]
