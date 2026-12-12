# ReelVault

**ReelVault** is a 100% standalone Android app (Flutter + on-device `youtubedl-android` with `yt-dlp` and `ffmpeg`) for downloading **public Facebook and Instagram Reels** up to **1080p MP4** straight to your phone's Gallery — with **no PC or server required**.

## Features
- **100% On-Device**: Works anywhere over Wi-Fi or mobile data even when your PC is off.
- **Up to 1080p Full HD**: Automatically selects and merges the best video + audio stream up to 1080p into an Android-compatible MP4.
- **Android Share Intent**: Tap **Share → ReelVault** directly inside Facebook or Instagram to auto-load and preview the Reel.
- **Direct Gallery Save**: Saves videos into your phone's Gallery (`Movies/ReelVault`) using modern Android MediaStore APIs.
- **Built-in `yt-dlp` Updater**: Update the extractor right from the app's Settings sheet if Facebook/Instagram changes its format.
- **Dark-First Material 3 UI**: Deep charcoal theme with purple/indigo accent (plus Light and Auto theme modes).

## How to Build & Download the APK (No Local Android SDK Needed)

1. Create a new repository on GitHub (public or private).
2. Push this `reelvault` folder to GitHub:
   ```powershell
   cd c:\Users\pc\Desktop\SalmanAi\reelvault
   git init -b main
   git add .
   git commit -m "Initial ReelVault app"
   git remote add origin https://github.com/<YOUR_USERNAME>/<YOUR_REPO>.git
   git push -u origin main
   ```
3. Open your GitHub repository → **Actions** tab → click the **Build ReelVault Android APK** workflow run.
4. Once it completes (~3–5 minutes), download the **`ReelVault-release-apks`** artifact zip.
5. Unzip and transfer **`app-arm64-v8a-release.apk`** (for modern Android phones) to your phone and install it.

## Note on Public Reels
ReelVault only supports publicly accessible Facebook and Instagram Reels. Private posts or Reels behind a login wall cannot be downloaded.
