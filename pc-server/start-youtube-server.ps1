# Runs the ReelVault server on this PC, so YouTube sees a home connection.
param(
    # Address to listen on. Defaults to this PC's address on the home network.
    [string]$ListenAddress,
    # Windows can reserve ports below 15000 for itself, so use a higher one.
    [int]$Port = 18765
)

$backend = Join-Path (Split-Path $PSScriptRoot -Parent) 'backend'
$scripts = Join-Path $backend '.venv\Scripts'
$python = Join-Path $scripts 'python.exe'

function Exit-WithMessage([string]$Message) {
    Write-Host ''
    Write-Host $Message -ForegroundColor Red
    exit 1
}

if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue)) {
    Exit-WithMessage 'FFmpeg is missing. Install it with: winget install Gyan.FFmpeg'
}

if (-not (Test-Path $python)) {
    if (-not (Get-Command python -ErrorAction SilentlyContinue)) {
        Exit-WithMessage 'Python is missing. Install Python 3.12 from python.org, then try again.'
    }
    Write-Host 'First-time setup. This can take a few minutes...'
    python -m venv (Join-Path $backend '.venv')
}

Write-Host 'Checking for updates...'
$pipOptions = '--quiet', '--disable-pip-version-check', '--timeout', '10', '--retries', '1'
& $python -m pip install @pipOptions -r (Join-Path $backend 'requirements.txt')
& $python -m pip install @pipOptions -U 'yt-dlp[default,curl-cffi,deno]'
if ($LASTEXITCODE -ne 0) {
    Write-Host 'Could not update yt-dlp. Using the installed version.' -ForegroundColor Yellow
}
& $python -c 'import curl_cffi, fastapi, uvicorn, yt_dlp'
if ($LASTEXITCODE -ne 0) {
    Exit-WithMessage 'Setup did not finish. Check your internet connection and try again.'
}

if (-not $ListenAddress) {
    $network = Get-NetIPConfiguration |
        Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } |
        Select-Object -First 1
    if (-not $network) {
        Exit-WithMessage 'This PC is not connected to a network.'
    }
    $ListenAddress = @($network.IPv4Address)[0].IPAddress
}

try {
    $probe = New-Object Net.Sockets.TcpListener ([Net.IPAddress]$ListenAddress), $Port
    $probe.Start()
    $probe.Stop()
} catch {
    Exit-WithMessage "Port $Port is not available. The server may already be running in another window."
}

Write-Host ''
Write-Host 'Ready. ReelVault finds this PC by itself when your phone is on the same Wi-Fi.' -ForegroundColor Green
Write-Host "If it does not, enter this address in Settings > YouTube: http://${ListenAddress}:$Port"
Write-Host 'Keep this window open. Press Ctrl+C to stop the server.'
Write-Host ''

# yt-dlp finds its JavaScript runtime (deno) on PATH.
$env:PATH = "$scripts;$env:PATH"
$env:REELVAULT_DISCOVERY_HTTP_PORT = $Port
Set-Location $backend
& $python -m uvicorn app.main:app --host $ListenAddress --port $Port
