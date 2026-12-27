# ReelVault

**ReelVault** is a lightweight (~18–22 MB) Flutter Android app paired with a free cloud FastAPI + `yt-dlp` + `ffmpeg` backend for downloading public **Facebook and Instagram Reels**, **X videos** and short **YouTube videos** in **1080p MP4** or **Audio-Only MP3** — working 24/7 even when your PC is off.

## 1. Deploy the Free Backend on Render (2 minutes)
1. Go to [dashboard.render.com](https://dashboard.render.com) and sign in with GitHub.
2. Click **New + → Blueprint** (or **Web Service**), select your **`reelvault`** repository, and click **Apply** (`render.yaml` automatically configures the free Docker service).
3. Copy your live backend URL once deployed (shown at the top of your Render service page, e.g., `https://YOUR-SERVICE.onrender.com`).

## 2. Download & Install the Lightweight APK
1. Open the **Actions** tab in your GitHub repository → download **`ReelVault-arm64-apk`** (~18–22 MB).
2. Install `app-release.apk` on your Android phone.
3. Open **Settings** (bottom-left) → **Cloud** → paste your Render URL → tap **Save & Test Connection**. APKs built with the `REELVAULT_SERVER_URL` secret already have it.
4. Copy a public Facebook, Instagram, X, or YouTube link and tap **Paste a link**. Videos go to the Gallery (`Movies/ReelVault`) and sounds to `Music/ReelVault`.
5. Or tap **Share → ReelVault** in another app. A small card saves the video without opening ReelVault, using your last choices. Turn this off under **Settings → Saving**.

## 3. When Instagram Reels Fail
- **Check the server:** open `https://YOUR-SERVICE.onrender.com/health`. `impersonation_available` must be `true`; without it Instagram blocks most anonymous requests.
- **Update yt-dlp:** the server installs the newest version each time it starts. To force an update, restart the service in Render.
- **"Temporarily blocking the server":** Instagram limits cloud server addresses more than home connections. Wait a few minutes before trying again.
- **Reels that need a login (optional):** export Instagram cookies in Netscape `cookies.txt` format, base64-encode the file, and save it in Render as a secret environment variable named `IG_COOKIES_B64`. Instagram may flag or ban the account, so do not use your main one. Never commit cookies to this repository.

**X (Twitter):** works with public posts that contain a video of up to 20 minutes (`MAX_X_MINUTES` changes the limit). If a post has several videos, the first is saved unless the link ends in `/video/2` and so on. Broadcasts, Spaces, protected accounts and sensitive posts that need a login are not supported.

## 4. YouTube
- Works with single videos and Shorts up to 10 minutes. To change the limit, set the `MAX_YOUTUBE_MINUTES` environment variable on the server.
- YouTube usually blocks cloud servers such as Render, so run the YouTube server on a Windows PC at home:
  1. Install Python 3.12 and FFmpeg (`winget install Gyan.FFmpeg`).
  2. Double-click `pc-server/start-youtube-server.cmd`. If Windows Firewall asks, allow access.
  3. Connect your phone to the same Wi-Fi and use a YouTube link. ReelVault finds the PC by itself. If your router blocks this, enter the address shown in the window under **Settings → YouTube**.
- Keep that window open while downloading. Facebook, Instagram and X still use the cloud server, so they work when the PC is off.
- The PC server has no password, so only run it on a network you trust.
- YouTube's terms do not allow downloads without permission. Use it for your own videos, or ones you have permission to save.

## 5. Permanent APK Signing (one-time setup)
Android only installs an update over an existing app if both were signed with the same key. Add these two repository secrets under **Settings → Secrets and variables → Actions**:
- `ANDROID_KEYSTORE_BASE64`: the PKCS12 keystore (key alias `reelvault`), base64-encoded
- `ANDROID_KEYSTORE_PASSWORD`: its password

Keep a private backup of both, and never commit them. Without the key, you cannot publish an update that installs over the app. If the secrets are missing, the build still works but uses a temporary key.
