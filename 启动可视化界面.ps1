[CmdletBinding()]
param(
    [switch]$UseWslWebUi,
    [string]$Distribution = "Ubuntu-22.04",
    [ValidateRange(1, 65535)]
    [int]$Port = 7860
)

$ErrorActionPreference = "Stop"
$ProjectDir = $PSScriptRoot

if (-not $UseWslWebUi) {
    $portableExe = Join-Path $ProjectDir "dist-portable\AI-Audio-Windows-Portable\AI Audio.exe"
    if (-not (Test-Path -LiteralPath $portableExe -PathType Leaf)) {
        throw "Windows portable client not found: $portableExe`nBuild it with: npm run client:portable"
    }

    Write-Host "Starting AI Audio Windows portable client"
    Write-Host "Project: $ProjectDir"
    Start-Process -FilePath $portableExe | Out-Null
    return
}

$url = "http://127.0.0.1:$Port"
Write-Host "Starting optional WSL Web UI"
Write-Host "Project: $ProjectDir"
Write-Host "Distribution: $Distribution"
Write-Host "URL: $url"

$listener = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
if (-not $listener) {
    $wslProjectDir = "/mnt/$($ProjectDir.Substring(0, 1).ToLower())/$($ProjectDir.Substring(3).Replace('\', '/'))"
    $arguments = @(
        "-d", $Distribution,
        "--",
        "bash", "-lc",
        "cd '$wslProjectDir' && mkdir -p logs && source ~/venvs/faster-whisper/env.sh && python scripts/app.py --host 127.0.0.1 --port $Port > logs/webui.log 2>&1"
    )
    Start-Process -WindowStyle Hidden -FilePath "wsl.exe" -ArgumentList $arguments

    $ready = $false
    for ($i = 0; $i -lt 30; $i++) {
        Start-Sleep -Seconds 1
        $listener = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
        if ($listener) {
            $ready = $true
            break
        }
    }

    if (-not $ready) {
        throw "WSL Web UI did not become ready. Check logs\webui.log in $wslProjectDir."
    }
}

Start-Process $url | Out-Null
Write-Host "WSL Web UI is running: $url"
