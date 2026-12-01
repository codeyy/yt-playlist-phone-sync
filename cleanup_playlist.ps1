# ==============================================================================
# YouTube Playlist Daily Cleanup (Runs at 5:00 PM)
# Deletes everything inside the folder C:\shared\my_songs.
# ==============================================================================

$ErrorActionPreference = "Continue"

$ScriptsDir     = "C:\Scripts"
$SharedSongsDir = "C:\shared\my_songs"
$LogFile        = Join-Path $ScriptsDir "cleanup_log.txt"

$Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
Add-Content -Path $LogFile -Value "[$Timestamp] Starting daily cleanup for $SharedSongsDir..."

if (Test-Path -LiteralPath $SharedSongsDir) {
    $Items = Get-ChildItem -LiteralPath $SharedSongsDir -Force
    $ItemCount = ($Items | Measure-Object).Count

    if ($ItemCount -gt 0) {
        foreach ($Item in $Items) {
            try {
                Remove-Item -LiteralPath $Item.FullName -Recurse -Force -ErrorAction Stop
                Add-Content -Path $LogFile -Value "  [DELETED] $($Item.Name)"
            } catch {
                Add-Content -Path $LogFile -Value "  [FAILED] Could not delete $($Item.Name) - $_"
            }
        }
        $EndTimestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -Path $LogFile -Value "[$EndTimestamp] Cleanup complete. Removed $ItemCount item(s)."
    } else {
        $EndTimestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        Add-Content -Path $LogFile -Value "[$EndTimestamp] Folder $SharedSongsDir is already empty."
    }
} else {
    $EndTimestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $LogFile -Value "[$EndTimestamp] Directory $SharedSongsDir does not exist."
}
