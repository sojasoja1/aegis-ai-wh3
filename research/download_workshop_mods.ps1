<#
.SYNOPSIS
    Downloads the top 20 Total War: WARHAMMER III (App ID 1142710) AI Workshop mods
    into dedicated per-mod subfolders under research\mods\ using official SteamCMD,
    preserving original downloaded files read-only and unchanged.

.DESCRIPTION
    Total War: WARHAMMER III (App ID 1142710) restricts Steam Workshop depot decryption
    keys to authenticated Steam accounts owning the game (anonymous login fails with
    "Missing decryption key"). Run this script interactively with your own Steam username
    to fetch any unsubscribed mods into the research folder.

.EXAMPLE
    .\download_workshop_mods.ps1 -SteamUser "your_steam_username"
#>
param(
    [Parameter(Mandatory=$true)]
    [string]$SteamUser,

    [string]$SteamCmdPath = "C:\Users\retar\.gemini\antigravity\brain\e782d88f-c203-4b5c-87fd-b7f0093f15a4\scratch\tools\steamcmd\steamcmd.exe",

    [string]$ResearchModsDir = "c:\Users\retar\OneDrive\Desktop\AIMod\research\mods"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $SteamCmdPath)) {
    throw "SteamCMD not found at $SteamCmdPath. Download from https://steamcdn-a.akamaihd.net/client/installer/steamcmd.zip"
}

$mods = @(
    @{ Id = "2978779730"; Slug = "DeepWar_AI" },
    @{ Id = "2905096541"; Slug = "Hecleas_AI_Overhaul" },
    @{ Id = "3575054982"; Slug = "Hecleas_Grand_Strategy" },
    @{ Id = "2854310042"; Slug = "Organic_AI_Overhaul" },
    @{ Id = "2792395073"; Slug = "Stronger_And_Fairer_AI" },
    @{ Id = "3735394765"; Slug = "AI_Idle_Cluster_Breaker" },
    @{ Id = "3814670528"; Slug = "AI_Declares_War_NEW" },
    @{ Id = "2974581654"; Slug = "AI_Construction_Priorities_Reworked" },
    @{ Id = "2935815665"; Slug = "AI_Army_Tasks_and_Strategy" },
    @{ Id = "3617312541"; Slug = "Better_AI_Army_Builder" },
    @{ Id = "2789853654"; Slug = "AI_Recruitment_and_Army_Compositions" },
    @{ Id = "3428755738"; Slug = "AI_Coordinated_Assault" },
    @{ Id = "3851924234"; Slug = "Ultimate_Battle_Scripts" },
    @{ Id = "3865486984"; Slug = "Battle_AI_Overhaul_Kiyo" },
    @{ Id = "3377530966"; Slug = "Battle_AI_Tweaks_Vanilla" },
    @{ Id = "3350186824"; Slug = "Hecleas_Battle_Overhaul" },
    @{ Id = "3836639771"; Slug = "Ranged_Units_Not_Firing_Fix" },
    @{ Id = "3484979921"; Slug = "Improved_Unit_Behavior" },
    @{ Id = "2846183349"; Slug = "Siege_AI_and_Mechanics_Overhaul" },
    @{ Id = "2848282302"; Slug = "Better_Siege_AI" }
)

$staging = Join-Path $ResearchModsDir "_steamcmd_staging"
New-Item -ItemType Directory -Force -Path $staging | Out-Null

# Build a single SteamCMD runscript so you only authenticate once
$scriptFile = Join-Path $staging "download_batch.txt"
$lines = @(
    "@ShutdownOnFailedCommand 0",
    "@NoPromptForPassword 0",
    "force_install_dir `"$staging`"",
    "login $SteamUser"
)
foreach ($m in $mods) {
    $lines += "workshop_download_item 1142710 $($m.Id)"
}
$lines += "quit"
Set-Content -Path $scriptFile -Value $lines -Encoding ASCII

Write-Host "Running SteamCMD batch download for $($mods.Count) Warhammer III AI mods..." -ForegroundColor Cyan
& $SteamCmdPath +runscript "$scriptFile"

$wsContent = Join-Path $staging "steamapps\workshop\content\1142710"
foreach ($m in $mods) {
    $src = Join-Path $wsContent $m.Id
    $dst = Join-Path $ResearchModsDir "$($m.Id)_$($m.Slug)"
    if (Test-Path $src) {
        New-Item -ItemType Directory -Force -Path $dst | Out-Null
        Get-ChildItem $src -File | ForEach-Object {
            $target = Join-Path $dst $_.Name
            if (-not (Test-Path $target)) {
                Copy-Item $_.FullName $target
                Set-ItemProperty -Path $target -Name IsReadOnly -Value $true
                Write-Host "Organized (read-only): $target" -ForegroundColor Green
            }
        }
    } else {
        Write-Warning "Item $($m.Id) ($($m.Slug)) was not downloaded."
    }
}
Write-Host "Done! Original downloaded files are preserved read-only under $ResearchModsDir." -ForegroundColor Cyan
