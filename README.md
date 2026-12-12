# ReelVault

**ReelVault** is a lightweight (~18–22 MB) Flutter Android app paired with a free cloud FastAPI + `yt-dlp` + `ffmpeg` backend for downloading public **Facebook and Instagram Reels** in **1080p MP4** or **Audio-Only MP3** — working 24/7 even when your PC is off.

## 1. Deploy the Free Backend on Render (2 minutes)
1. Go to [dashboard.render.com](https://dashboard.render.com) and sign in with GitHub.
2. Click **New + → Blueprint** (or **Web Service**), select your **`reelvault`** repository, and click **Apply** (`render.yaml` automatically configures the free Docker service).
3. Copy your live backend URL once deployed (e.g., `https://reelvault-api.onrender.com`).

## 2. Download & Install the Lightweight APK
1. Open the **Actions** tab in your GitHub repository → download **`ReelVault-arm64-apk`** (~18–22 MB).
2. Install `app-release.apk` on your Android phone.
3. Open **Settings** (top-right) → paste your Render URL → tap **Save & Test Connection**.
4. Paste or share any public Facebook or Instagram Reel link → tap **Save Video** (Gallery `Movies/ReelVault`) or **Save Audio Only (MP3)** (`Music/ReelVault`).
