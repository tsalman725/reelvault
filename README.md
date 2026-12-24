# ReelVault

**ReelVault** is a lightweight (~18–22 MB) Flutter Android app paired with a free cloud FastAPI + `yt-dlp` + `ffmpeg` backend for downloading public **Facebook and Instagram Reels** in **1080p MP4** or **Audio-Only MP3** — working 24/7 even when your PC is off.

## 1. Deploy the Free Backend on Render (2 minutes)
1. Go to [dashboard.render.com](https://dashboard.render.com) and sign in with GitHub.
2. Click **New + → Blueprint** (or **Web Service**), select your **`reelvault`** repository, and click **Apply** (`render.yaml` automatically configures the free Docker service).
3. Copy your live backend URL once deployed (shown at the top of your Render service page, e.g., `https://YOUR-SERVICE.onrender.com`).

## 2. Download & Install the Lightweight APK
1. Open the **Actions** tab in your GitHub repository → download **`ReelVault-arm64-apk`** (~18–22 MB).
2. Install `app-release.apk` on your Android phone.
3. Open **Settings** (top-right) → paste your Render URL → tap **Save & Test Connection**.
4. Paste or share any public Facebook or Instagram Reel link → tap **Save Video** (Gallery `Movies/ReelVault`) or **Save Audio Only (MP3)** (`Music/ReelVault`).

## 3. When Instagram Reels Fail
- **Check the server:** open `https://YOUR-SERVICE.onrender.com/health`. `impersonation_available` must be `true`; without it Instagram blocks most anonymous requests.
- **Update yt-dlp:** the server installs the newest version each time it starts. To force an update, restart the service in Render.
- **"Temporarily blocking the server":** Instagram limits cloud server addresses more than home connections. Wait a few minutes before trying again.
- **Reels that need a login (optional):** export Instagram cookies in Netscape `cookies.txt` format, base64-encode the file, and save it in Render as a secret environment variable named `IG_COOKIES_B64`. Instagram may flag or ban the account, so do not use your main one. Never commit cookies to this repository.
