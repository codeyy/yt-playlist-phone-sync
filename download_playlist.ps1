# ==============================================================================
# YouTube Playlist Daily Downloader (Runs at 2:00 PM)
# 1. Fetches all playlist items via YouTube Data API v3 (using YOUTUBE_API_KEY env var).
# 2. Compares sanitized titles against existing .mp4 files in Documents\my_songs.
# 3. Runs yt-dlp ONLY on songs that do not exist locally.
# 4. Copies newly downloaded .mp4 files to C:\shared\my_songs.
# ==============================================================================

$ErrorActionPreference = "Continue"

$PlaylistUrl    = "https://youtube.com/playlist?list=PLSpNtjAKtUBZc5qILKDUckWlJ5rznweXw&si=vyF7fjoX9T_iehY_"
$ScriptsDir     = "C:\Scripts"
$LogFile        = Join-Path $ScriptsDir "download_log.txt"
$BatchFile      = Join-Path $ScriptsDir "missing_urls.txt"

# Resolve Documents\my_songs (handles both standard and OneDrive-redirected Documents)
$DocsFolder = [Environment]::GetFolderPath('MyDocuments')
if (-not $DocsFolder -or -not (Test-Path -LiteralPath $DocsFolder)) {
    $DocsFolder = Join-Path $env:USERPROFILE "Documents"
}
$MySongsDir     = Join-Path $DocsFolder "my_songs"
$SharedSongsDir = "C:\shared\my_songs"

# Ensure directories exist
foreach ($Dir in @($MySongsDir, $SharedSongsDir, $ScriptsDir)) {
    if (-not (Test-Path -LiteralPath $Dir)) {
        New-Item -ItemType Directory -Path $Dir -Force | Out-Null
    }
}

function Write-Log {
    param([string]$Message)
    $Ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $LogFile -Value "[$Ts] $Message"
}

function ConvertTo-YtDlpSafeTitle {
    param([string]$Title)
    if ([string]::IsNullOrEmpty($Title)) { return "" }
    $sb = [System.Text.StringBuilder]::new($Title.Length)
    foreach ($ch in $Title.ToCharArray()) {
        $code = [int]$ch
        if ($code -lt 32 -or $code -eq 127) { continue }
        switch ($ch) {
            '"'  { [void]$sb.Append([char]0xFF02); break }
            '*'  { [void]$sb.Append([char]0xFF0A); break }
            '/'  { [void]$sb.Append([char]0x29F8); break }
            ':'  { [void]$sb.Append([char]0xFF1A); break }
            '<'  { [void]$sb.Append([char]0xFF1C); break }
            '>'  { [void]$sb.Append([char]0xFF1E); break }
            '?'  { [void]$sb.Append([char]0xFF1F); break }
            '\'  { [void]$sb.Append([char]0x29F9); break }
            '|'  { [void]$sb.Append([char]0xFF5C); break }
            default { [void]$sb.Append($ch) }
        }
    }
    return $sb.ToString().Trim()
}

$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
Write-Log "Starting daily playlist download (YouTube Data API v3 pre-check)..."

# Fetch YouTube API key from environment variables (never hardcoded)
$ApiKey = $env:YOUTUBE_API_KEY
if ([string]::IsNullOrWhiteSpace($ApiKey)) {
    $ApiKey = [Environment]::GetEnvironmentVariable("YOUTUBE_API_KEY", "User")
}
if ([string]::IsNullOrWhiteSpace($ApiKey)) {
    $ApiKey = [Environment]::GetEnvironmentVariable("YOUTUBE_API_KEY", "Machine")
}
if ([string]::IsNullOrWhiteSpace($ApiKey)) {
    Write-Log "ERROR: Environment variable YOUTUBE_API_KEY is not set. Aborting."
    exit 1
}

# Extract playlist ID from URL
if ($PlaylistUrl -match '[?&]list=([^&]+)') {
    $PlaylistId = $Matches[1]
} else {
    Write-Log "ERROR: Could not extract playlist ID from URL: $PlaylistUrl"
    exit 1
}

# Build index of existing local .mp4 files
$BeforeFiles = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$ExistingStems = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
Get-ChildItem -LiteralPath $MySongsDir -Filter "*.mp4" -File | ForEach-Object {
    [void]$BeforeFiles.Add($_.FullName)
    [void]$ExistingStems.Add([System.IO.Path]::GetFileNameWithoutExtension($_.Name))
}

# Fetch all playlist items at once via YouTube Data API v3 (50 items per page)
$AllItems = @()
$PageToken = $null
try {
    do {
        $Uri = "https://www.googleapis.com/youtube/v3/playlistItems?part=snippet&playlistId=$([uri]::EscapeDataString($PlaylistId))&maxResults=50&key=$([uri]::EscapeDataString($ApiKey))"
        if ($PageToken) {
            $Uri += "&pageToken=$([uri]::EscapeDataString($PageToken))"
        }
        $Resp = Invoke-RestMethod -Uri $Uri -Method Get -ErrorAction Stop
        if ($Resp.items) {
            $AllItems += $Resp.items
        }
        $PageToken = $Resp.nextPageToken
    } while ($PageToken)
} catch {
    $SafeErr = ("$_") -replace 'key=[^&\s]+', 'key=***'
    Write-Log "ERROR fetching playlist from YouTube API: $SafeErr"
    exit 1
}

# Identify songs not present locally
$MissingVideos = @()
$SeenVideoIds = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)

foreach ($Item in $AllItems) {
    $Title = $Item.snippet.title
    $VidId = $Item.snippet.resourceId.videoId
    if ([string]::IsNullOrWhiteSpace($VidId)) { continue }
    if ($Title -eq "Private video" -or $Title -eq "Deleted video") { continue }
    if (-not $SeenVideoIds.Add($VidId)) { continue }

    $SafeTitle = ConvertTo-YtDlpSafeTitle -Title $Title
    $SafeTitleNoTrailingDot = $SafeTitle.TrimEnd('.')

    $ExistsLocally = $ExistingStems.Contains($SafeTitle) -or
                     $ExistingStems.Contains($SafeTitleNoTrailingDot) -or
                     $ExistingStems.Contains($Title)

    if (-not $ExistsLocally) {
        $MissingVideos += [PSCustomObject]@{
            VideoId = $VidId
            Title   = $Title
            Url     = "https://www.youtube.com/watch?v=$VidId"
        }
    }
}

Write-Log "API check complete: $($AllItems.Count) playlist items, $($ExistingStems.Count) local files, $($MissingVideos.Count) missing/to-check."

if ($MissingVideos.Count -eq 0) {
    $Stopwatch.Stop()
    Write-Log "All songs already exist locally. Nothing to download. Elapsed: $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2))s."
    exit 0
}

# Write missing URLs to batch file (UTF-8 without BOM) and run yt-dlp ONLY for those songs
[string[]]$MissingUrls = $MissingVideos | ForEach-Object { $_.Url }
[System.IO.File]::WriteAllLines($BatchFile, $MissingUrls, [System.Text.UTF8Encoding]::new($false))

$OutputTemplate = Join-Path $MySongsDir "%(title)s.%(ext)s"
$ytDlpArgs = @(
    "-f", "bv*[ext=mp4]+ba[ext=m4a]/b[ext=mp4]/bv*+ba/b",
    "--merge-output-format", "mp4",
    "--no-overwrites",
    "--ignore-errors",
    "--no-warnings",
    "--batch-file", "$BatchFile",
    "-o", "$OutputTemplate"
)

try {
    & yt-dlp $ytDlpArgs
    $ExitCode = $LASTEXITCODE

    # Clean up temporary batch file
    Remove-Item -LiteralPath $BatchFile -Force -ErrorAction SilentlyContinue

    # Find newly downloaded files
    $NewFiles = Get-ChildItem -LiteralPath $MySongsDir -Filter "*.mp4" -File | Where-Object {
        -not $BeforeFiles.Contains($_.FullName)
    }

    $NewCount = ($NewFiles | Measure-Object).Count
    Write-Log "yt-dlp finished (exit code $ExitCode). Newly downloaded tracks: $NewCount"

    # Copy new files to C:\shared\my_songs
    if ($NewCount -gt 0) {
        foreach ($File in $NewFiles) {
            try {
                Copy-Item -LiteralPath $File.FullName -Destination $SharedSongsDir -Force
                Write-Log "  [COPIED] $($File.Name) -> $SharedSongsDir"
            } catch {
                Write-Log "  [COPY FAILED] $($File.Name) - $_"
            }
        }
    } else {
        Write-Log "No new files to copy to $SharedSongsDir."
    }

    $Stopwatch.Stop()
    Write-Log "Finished daily run. Elapsed: $([math]::Round($Stopwatch.Elapsed.TotalSeconds, 2))s."
} catch {
    Remove-Item -LiteralPath $BatchFile -Force -ErrorAction SilentlyContinue
    Write-Log "ERROR running yt-dlp: $_"
    exit 1
}
