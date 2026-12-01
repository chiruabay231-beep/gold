# Why the website / app cannot reach the gold bot's server, and a restart of everything with -Fix.
#
# Check (any PowerShell window on the Windows machine):
#   irm https://raw.githubusercontent.com/chiruabay231-beep/gold/claude/ios-backtest-custom-indicators-jptyoz/bot-server/doctor.ps1 | iex
# Check and restart the server + its tunnel (PowerShell "Run as Administrator"):
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/chiruabay231-beep/gold/claude/ios-backtest-custom-indicators-jptyoz/bot-server/doctor.ps1))) -Fix
# Windows' DNS back to automatic: add -ResetDns (with -Cloudflare or -Fix it restarts too).
# Leave ngrok for Cloudflare's free tunnel (no data limit; the address changes on each start, the website and the
# app find it by the server's password), then restart:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/chiruabay231-beep/gold/claude/ios-backtest-custom-indicators-jptyoz/bot-server/doctor.ps1))) -Cloudflare
# Tailscale Funnel instead (a fixed address https://<máy>.<mạng>.ts.net, no limit on restarts; installs Tailscale, asks
# to sign in once in the browser and to enable Funnel once), PowerShell "Run as Administrator":
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/chiruabay231-beep/gold/claude/ios-backtest-custom-indicators-jptyoz/bot-server/doctor.ps1))) -Tailscale

param([switch]$Fix, [switch]$Cloudflare, [switch]$Tailscale, [switch]$ResetDns, [string]$Dir = "C:\GoldBot")
# Run with "| iex" this shares the window's settings: errors silenced below are shown again once it is done.
$doctorEAP = $ErrorActionPreference
try {
if ($Cloudflare -or $Tailscale) { $Fix = $true }
if ($ResetDns) {
    # Windows' DNS back to automatic (what the network gives), as before 1.1.1.1 / 8.8.8.8 were set.
    Get-NetAdapter | Where-Object { $_.Status -eq "Up" } | ForEach-Object { Set-DnsClientServerAddress -InterfaceIndex $_.ifIndex -ResetServerAddresses }
    Clear-DnsClientCache
    Write-Host "✅ DNS của Windows đã về mặc định (tự động)" -ForegroundColor Green
}

$ErrorActionPreference = "SilentlyContinue"
function Ok($t) { Write-Host "✅ $t" -ForegroundColor Green }
function Bad($t) { Write-Host "❌ $t" -ForegroundColor Red }
function Info($t) { Write-Host "   $t" -ForegroundColor Gray }

Write-Host ""
Write-Host "==================== KIỂM TRA MÁY CHỦ BOT ====================" -ForegroundColor Cyan
if (-not (Test-Path $Dir)) { Bad "Không thấy thư mục $Dir"; return }
$cfg = Get-Content (Join-Path $Dir "config.json") -Raw | ConvertFrom-Json
$port = if ($cfg.port) { [int]$cfg.port } else { 8787 }
$token = [string]$cfg.ngrok_token
$domain = ([string]$cfg.ngrok_domain) -replace "^https?://", "" -replace "/$", ""
$problems = @()

# 1. The scheduled task and the server's process.
$task = Get-ScheduledTask -TaskName "GoldBot"
if ($task) { if ($task.State -eq "Running") { Ok "Tác vụ GoldBot đang chạy" } else { Bad "Tác vụ GoldBot: $($task.State)"; $problems += "task" } }
else { Bad "Không có tác vụ GoldBot (chạy lại bộ cài)"; $problems += "task" }
$py = Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { $_.CommandLine -like "*bot_server.py*" }
$main = $py | Where-Object { $_.CommandLine -notlike "*--instance*" }
if ($main) { Ok "Máy chủ bot (python) đang chạy" } else { Bad "Máy chủ bot (python) KHÔNG chạy"; $problems += "server" }

# 2. The server answers on this machine.
try {
    $ping = Invoke-RestMethod -Uri "http://127.0.0.1:$port/ping" -TimeoutSec 5
    Ok "Máy chủ trả lời trên máy này (bản $($ping.version), cổng $port)"
} catch { Bad "Máy chủ KHÔNG trả lời trên cổng $port"; $problems += "local" }

# 3. Internet, the tunnel's process and its address from outside.
if (Test-NetConnection "ngrok.com" -Port 443 -InformationLevel Quiet) { Ok "Có Internet" } else { Bad "Không ra được Internet (mạng của máy ảo / Mac)"; $problems += "net" }
$tsExe = "C:\Program Files\Tailscale\tailscale.exe"
if ([string]$cfg.tunnel_mode -eq "tailscale") {
    $svc = Get-Service Tailscale
    $tsState = if (Test-Path $tsExe) { (& $tsExe status --json 2>$null | ConvertFrom-Json).BackendState } else { "" }
    if ($svc -and $svc.Status -eq "Running" -and $tsState -eq "Running") { Ok "Đường hầm Tailscale đang chạy" }
    else { Bad "Đường hầm Tailscale KHÔNG chạy (dịch vụ: $($svc.Status), trạng thái: $tsState)"; $problems += "tunnel" }
} else {
    $tunnel = Get-Process ngrok, cloudflared
    if ($tunnel) { Ok "Đường hầm đang chạy ($($tunnel.ProcessName -join ', '))" } else { Bad "Đường hầm (ngrok / cloudflared) KHÔNG chạy"; $problems += "tunnel" }
}
# The public address: ngrok's fixed domain, else the one the server got (Cloudflare's changes on each start).
$public = if ($domain) { "https://$domain" } else { (Get-Content (Join-Path $Dir "tunnel.txt") -ErrorAction SilentlyContinue | Select-Object -First 1) }
if ($public) {
    try {
        $r = Invoke-WebRequest -Uri "$public/ping" -Headers @{ "ngrok-skip-browser-warning" = "1" } -TimeoutSec 15 -UseBasicParsing
        if ($r.Content -match "gold-bot") { Ok "Từ Internet vào được: $public" } else { Bad "$public trả lời lạ"; $problems += "public" }
    } catch { Bad "Từ Internet KHÔNG vào được $public ($($_.Exception.Message))"; $problems += "public" }
} else { Bad "Máy chủ chưa có địa chỉ Internet"; $problems += "public" }

# 4. MT5.
$mt5 = Get-Process terminal64
if ($mt5) { Ok "MT5 đang mở ($($mt5.Count) cửa sổ)" } else { Bad "MT5 không mở"; $problems += "mt5" }

# 5. The last lines of the logs (the ngrok token hidden).
foreach ($name in @("server.log", "crash.log", "tunnel.log")) {
    $p = Join-Path $Dir $name
    if (Test-Path $p) {
        Write-Host ""
        Write-Host "--- $name (cuối) ---" -ForegroundColor Cyan
        Get-Content $p -Tail 8 -Encoding UTF8 | ForEach-Object { if ($token) { $_.Replace($token, "***") } else { $_ } } | ForEach-Object { Info $_ }
    }
}

# 6. The connection log (server 10.1+): what cut the website / app off, the newest last.
$netlog = Join-Path $Dir "netlog.log"
if (Test-Path $netlog) {
    Write-Host ""
    Write-Host "--- Nhật ký kết nối (20 dòng cuối) ---" -ForegroundColor Cyan
    Get-Content $netlog -Tail 20 -Encoding UTF8 | ForEach-Object {
        $p = $_ -split "`t", 3
        if ($p.Count -eq 3) { Info ("{0:dd/MM HH:mm:ss}  {1,-11} {2}" -f [DateTimeOffset]::FromUnixTimeSeconds([long]$p[0]).LocalDateTime, $p[1], $p[2]) }
    }
}

Write-Host ""
Write-Host "==================== KẾT LUẬN ====================" -ForegroundColor Cyan
if (-not $problems.Count) { Ok "Mọi thứ đều chạy. Web / app vẫn không vào được: tắt hẳn rồi mở lại, hoặc đăng nhập lại bằng mật khẩu máy chủ." }
if ($problems -contains "net") { Bad "Máy ảo mất mạng: trong VMware → Virtual Machine → Network Adapter → chọn lại 'Share with my Mac', hoặc khởi động lại máy ảo." }
if ($problems -contains "server" -or $problems -contains "local" -or $problems -contains "task") { Bad "Máy chủ bot đã dừng → chạy lệnh có -Fix để khởi động lại." }
if (($problems -contains "tunnel" -or $problems -contains "public") -and -not ($problems -contains "local")) { Bad "Máy chủ chạy nhưng đường hầm đứt → chạy lệnh có -Fix (ngrok) hoặc -Cloudflare để nối lại." }
if ($problems -contains "mt5") { Bad "MT5 chưa mở: mở MT5 (bot tự mở lại khi máy chủ khởi động)." }

if (-not $Fix) {
    if ($problems.Count) {
        Write-Host ""
        Write-Host "Sửa: mở PowerShell bằng 'Run as administrator' rồi dán:"
        Write-Host '  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/chiruabay231-beep/gold/claude/ios-backtest-custom-indicators-jptyoz/bot-server/doctor.ps1))) -Fix' -ForegroundColor Green
    }
    return
}

if ($Cloudflare) {
    # ngrok's token and domain out of the settings (kept aside in ngrok.backup.json to go back later).
    $path = Join-Path $Dir "config.json"
    $c = Get-Content $path -Raw | ConvertFrom-Json
    if ($c.ngrok_token) {
        [pscustomobject]@{ ngrok_token = $c.ngrok_token; ngrok_domain = $c.ngrok_domain } | ConvertTo-Json | Set-Content (Join-Path $Dir "ngrok.backup.json") -Encoding UTF8
        $c.PSObject.Properties.Remove("ngrok_token"); $c.PSObject.Properties.Remove("ngrok_domain")
        $c | ConvertTo-Json -Depth 8 | Set-Content $path -Encoding UTF8
    }
    $domain = ""
    Ok "Chuyển sang đường hầm Cloudflare (miễn phí, không giới hạn dung lượng)"
    # The machine's DNS is left as it is: the server names Cloudflare's edge itself when that DNS cannot.
    $c2 = Get-Content $path -Raw | ConvertFrom-Json
    $c2.PSObject.Properties.Remove("tunnel_mode")  # back from Tailscale
    $c2 | Add-Member -NotePropertyName tunnel_edge -NotePropertyValue $true -Force
    $c2 | ConvertTo-Json -Depth 8 | Set-Content $path -Encoding UTF8
}

if ($Tailscale) {
    Write-Host ""
    Write-Host "==================== TAILSCALE FUNNEL ====================" -ForegroundColor Cyan
    if (-not (Test-Path $tsExe)) {
        Write-Host "==> Cài Tailscale (vài phút)…" -ForegroundColor Yellow
        winget install --id Tailscale.Tailscale -e --silent --accept-package-agreements --accept-source-agreements | Out-Null
        if (-not (Test-Path $tsExe)) {
            # No winget: Tailscale's own installer for this Windows (ARM on a Mac's VMware, else x64).
            $arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "amd64" }
            $msi = Join-Path $env:TEMP "tailscale-setup.msi"
            try {
                Invoke-WebRequest "https://pkgs.tailscale.com/stable/tailscale-setup-latest-$arch.msi" -OutFile $msi -UseBasicParsing -ErrorAction Stop
                Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /quiet /norestart" -Wait
            } catch { Bad "Không tải được bộ cài Tailscale: $($_.Exception.Message)" }
        }
    }
    if (-not (Test-Path $tsExe)) { Bad "Chưa cài được Tailscale: tải ở https://tailscale.com/download/windows, cài xong chạy lại lệnh này"; return }
    Ok "Đã có Tailscale"
    $st = & $tsExe status --json 2>$null | ConvertFrom-Json
    if ($st.BackendState -ne "Running") {
        Write-Host "==> Đăng nhập Tailscale (một lần): mở đường link hiện ra bên dưới trong trình duyệt, đăng nhập bằng tài khoản" -ForegroundColor Yellow
        Write-Host "    Google / Microsoft / GitHub CỦA BẠN (không gửi link hay mật khẩu cho ai), xong quay lại cửa sổ này." -ForegroundColor Yellow
        # --unattended: keeps running while no one is logged in to Windows (after a restart / power cut).
        & $tsExe up --unattended
        $st = & $tsExe status --json 2>$null | ConvertFrom-Json
    } else {
        & $tsExe set --unattended 2>$null | Out-Null
    }
    if ($st.BackendState -ne "Running") { Bad "Tailscale chưa đăng nhập xong: chạy lại lệnh này"; return }
    $tsName = ([string]$st.Self.DNSName).TrimEnd(".")
    Ok "Tailscale đã đăng nhập: $tsName"
    Write-Host "==> Bật Funnel (cho web / app vào máy chủ từ Internet). Lần đầu nếu hiện đường link: mở nó, bấm Enable," -ForegroundColor Yellow
    Write-Host "    rồi quay lại đây (lệnh tự chạy tiếp)." -ForegroundColor Yellow
    & $tsExe funnel --bg $port
    if ($LASTEXITCODE -ne 0) { Bad "Chưa bật được Funnel: chạy lại lệnh này"; return }
    # The server that knows the Tailscale mode (10.0+), fetched here: the website cannot update it while it is unreachable.
    $new = Join-Path $Dir "bot_server.py.new"
    try {
        try {
            Invoke-WebRequest "https://raw.githubusercontent.com/chiruabay231-beep/gold/claude/ios-backtest-custom-indicators-jptyoz/bot-server/bot_server.py" -OutFile $new -UseBasicParsing -ErrorAction Stop
        } catch {
            # raw.githubusercontent.com busy (503 Backend.max_conn…): the same file through GitHub's API.
            Invoke-WebRequest "https://api.github.com/repos/chiruabay231-beep/gold/contents/bot-server/bot_server.py?ref=claude/ios-backtest-custom-indicators-jptyoz" `
                -Headers @{ Accept = "application/vnd.github.raw" } -OutFile $new -UseBasicParsing -ErrorAction Stop
        }
        if ((Get-Content $new -Raw -Encoding UTF8) -match 'tunnel_mode') { Move-Item $new (Join-Path $Dir "bot_server.py") -Force; Ok "Đã cập nhật máy chủ bot (bản có Tailscale)" }
        else { Remove-Item $new -Force; Bad "Bản máy chủ tải về chưa có Tailscale: chờ vài phút rồi chạy lại lệnh này" }
    } catch { Bad "Không tải được bản máy chủ mới: $($_.Exception.Message)" }
    $path = Join-Path $Dir "config.json"
    $c = Get-Content $path -Raw | ConvertFrom-Json
    $c | Add-Member -NotePropertyName tunnel_mode -NotePropertyValue "tailscale" -Force
    $c | ConvertTo-Json -Depth 8 | Set-Content $path -Encoding UTF8
    $domain = ""
    Ok "Máy chủ sẽ dùng địa chỉ cố định: https://$tsName"
}

Write-Host ""
Write-Host "==================== KHỞI ĐỘNG LẠI ====================" -ForegroundColor Cyan
Stop-ScheduledTask -TaskName "GoldBot"
Get-CimInstance Win32_Process -Filter "Name like 'python%'" | Where-Object { $_.CommandLine -like "*bot_server.py*" -or $_.CommandLine -like "*run.ps1*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like "*GoldBot*run.ps1*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Get-Process ngrok, cloudflared | Stop-Process -Force
Remove-Item (Join-Path $Dir "update.flag") -Force
Start-Sleep -Seconds 3
Start-ScheduledTask -TaskName "GoldBot"
Write-Host "Đã khởi động lại máy chủ bot và đường hầm. Chờ khoảng 1 phút..." -ForegroundColor Yellow
$ok = $false
foreach ($i in 1..12) {
    Start-Sleep -Seconds 5
    try { $null = Invoke-RestMethod -Uri "http://127.0.0.1:$port/ping" -TimeoutSec 3; $ok = $true; break } catch {}
}
if ($ok) { Ok "Máy chủ đã chạy lại" } else { Bad "Máy chủ chưa lên sau 1 phút: xem crash.log ở trên" }
if ($Cloudflare) {
    # Cloudflare gives a new address each start: wait for it, then try it from outside.
    $url = ""
    foreach ($i in 1..18) {
        Start-Sleep -Seconds 5
        $url = (Get-Content (Join-Path $Dir "tunnel.txt") -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($url -and $url -like "*trycloudflare.com*") { break }
    }
    if ($url) {
        Start-Sleep -Seconds 10
        try {
            $r = Invoke-WebRequest -Uri "$url/ping" -TimeoutSec 15 -UseBasicParsing
            if ($r.Content -match "gold-bot") { Ok "Đường hầm Cloudflare chạy: $url — mở lại web / app, đăng nhập bằng mật khẩu máy chủ (tự tìm địa chỉ mới)" }
        } catch { Bad "Có địa chỉ $url nhưng chưa vào được: chờ 1–2 phút rồi mở web / app" }
    } else { Bad "Chưa có địa chỉ Cloudflare sau 90 giây: xem tunnel.log (chạy lệnh kiểm tra)" }
}
if ($Tailscale) {
    # The fixed address: written by the server once it has the funnel; then tried from outside.
    $url = ""
    foreach ($i in 1..18) {
        Start-Sleep -Seconds 5
        $url = (Get-Content (Join-Path $Dir "tunnel.txt") -ErrorAction SilentlyContinue | Select-Object -First 1)
        if ($url -and $url -like "*.ts.net*") { break }
    }
    if ($url -like "*.ts.net*") {
        Start-Sleep -Seconds 5
        try {
            $r = Invoke-WebRequest -Uri "$url/ping" -TimeoutSec 20 -UseBasicParsing
            if ($r.Content -match "gold-bot") { Ok "Đường hầm Tailscale chạy: $url — mở lại web / app, đăng nhập bằng mật khẩu máy chủ (tự tìm địa chỉ mới)" }
        } catch { Bad "Có địa chỉ $url nhưng chưa vào được: chờ 1–2 phút (lần đầu Tailscale cấp chứng chỉ HTTPS) rồi mở web / app" }
    } else { Bad "Máy chủ chưa nhận địa chỉ Tailscale sau 90 giây: chạy lệnh kiểm tra (không có -Tailscale) và gửi ảnh" }
}
if ($domain) {
    Start-Sleep -Seconds 10
    try {
        $r = Invoke-WebRequest -Uri "https://$domain/ping" -Headers @{ "ngrok-skip-browser-warning" = "1" } -TimeoutSec 10 -UseBasicParsing
        if ($r.Content -match "gold-bot") { Ok "Từ Internet đã vào được: mở lại web / app" }
    } catch { Bad "Đường hầm chưa lên: chờ thêm 1–2 phút rồi chạy lại lệnh kiểm tra (không có -Fix)" }
}
} finally { $ErrorActionPreference = $doctorEAP }
