# YouTube Playlist Phone Sync

A personal Windows automation tool I made for myself Using Google Antigravity to automatically download new tracks from my YouTube playlist and stage them for syncing to my phone.

## How It Works

The workflow runs automatically every day via **Windows Task Scheduler** using two scripts:

1. **Daily Downloader (`2:00 PM` — `download_playlist.ps1`)**
   - Reads the `YOUTUBE_API_KEY` from environment variables (never hardcoded).
   - Fetches all items in the YouTube playlist in bulk using the **YouTube Data API v3** (`playlistItems`, 50 items per request).
   - Skips `Private video` and `Deleted video` entries.
   - Applies `yt-dlp`'s Windows filename sanitization rules and compares titles against existing `.mp4` files in `Documents\my_songs`.
   - Runs `yt-dlp` **only** on videos that do not exist locally, downloading and merging the best video + audio streams into `.mp4` format.
   - Copies only the **newly downloaded** `.mp4` files into `C:\shared\my_songs` (the shared staging folder used to sync to my phone).

2. **Daily Staging Cleanup (`5:00 PM` — `cleanup_playlist.ps1`)**
   - Clears everything inside `C:\shared\my_songs` once the staging window is over.
   - Keeps the permanent library in `Documents\my_songs` untouched.

## Repository Files

| File | Description |
| :--- | :--- |
| `download_playlist.ps1` | Fetches playlist metadata via YouTube Data API v3, downloads missing `.mp4` tracks with `yt-dlp`, and copies new files to `C:\shared\my_songs`. |
| `download_playlist.bat` | Hidden-window PowerShell wrapper invoked by Windows Task Scheduler at 2:00 PM. |
| `cleanup_playlist.ps1` | Empties the `C:\shared\my_songs` staging folder at 5:00 PM. |
| `cleanup_playlist.bat` | Hidden-window PowerShell wrapper invoked by Windows Task Scheduler at 5:00 PM. |

## Prerequisites

- **Windows 10/11** (PowerShell 5.1+ & Task Scheduler)
- **[yt-dlp](https://github.com/yt-dlp/yt-dlp)** installed and available in `PATH`
- **[FFmpeg](https://ffmpeg.org/)** installed and available in `PATH` (for merging video/audio streams into `.mp4`)
- A **YouTube Data API v3 Key**

## Setup

1. **Place the scripts in `C:\Scripts`** (or update `$ScriptsDir` inside the scripts if using a different folder).

2. **Set your YouTube Data API v3 key** as a User environment variable:
   ```powershell
   [Environment]::SetEnvironmentVariable("YOUTUBE_API_KEY", "YOUR_API_KEY_HERE", "User")
   ```

3. **Set your playlist URL** in `download_playlist.ps1`:
   ```powershell
   $PlaylistUrl = "https://youtube.com/playlist?list=YOUR_PLAYLIST_ID"
   ```

4. **Register the daily Windows Scheduled Tasks:**
   ```powershell
   schtasks /create /tn "YouTube_Playlist_Downloader_2PM" /tr "C:\Scripts\download_playlist.bat" /sc daily /st 14:00 /f
   schtasks /create /tn "YouTube_Playlist_Cleanup_5PM" /tr "C:\Scripts\cleanup_playlist.bat" /sc daily /st 17:00 /f
   ```

## Logs

Execution details are written locally (and excluded from git via `.gitignore`):
- `C:\Scripts\download_log.txt`
- `C:\Scripts\cleanup_log.txt`
