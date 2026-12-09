# FXJEFE autostart, run at Windows sign-in by the "FXJEFE autostart" scheduled task.
#  1. Eightcap MT5 (primary, C:\Program Files\MetaTrader 5, account number not stored here)
#  2. FTMO Global Markets MT5 (secondary)
#  3. Golden signal server on 127.0.0.1:8080, restarted if it exits.
# No credentials are stored here: each terminal logs in with the account it has saved.
# Whatever answers 127.0.0.1:8080 is what live EAs (G-Top777Amen) trade on when Algo Trading is on.

$ErrorActionPreference = 'Continue'
$Project   = 'C:\Users\jefem\Documents\FXJEFE_Project'
$Code      = 'C:\Users\jefem\user_documents_fxjefe_project'
$Python    = Join-Path $Code 'venv311\Scripts\python.exe'
$Server    = Join-Path $Code 'ai_server_golden_ltdmfix.py'
$Primary   = 'C:\Program Files\MetaTrader 5\terminal64.exe'
$Secondary = 'C:\Program Files\FTMO Global Markets MT5 Terminal\terminal64.exe'
$Port      = 8080
$LogDir    = Join-Path $Project 'Logs\autostart'

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir ('launcher_{0}.log' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))

# Everything runs in this visible console window: launcher lines and the server's own output.
$Host.UI.RawUI.WindowTitle = "FXJEFE autostart - golden server 127.0.0.1:$Port"

function Write-LauncherLog([string]$Message) {
    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    $line | Add-Content -Path $Log -Encoding utf8
}

function Start-Mt5Terminal([string]$Exe, [string]$Label) {
    if (-not (Test-Path $Exe)) { Write-LauncherLog "$Label not installed: $Exe"; return }
    $running = Get-Process terminal64 -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $Exe }
    if ($running) { Write-LauncherLog "$Label already running (pid $($running[0].Id))"; return }
    Start-Process -FilePath $Exe -WindowStyle Normal | Out-Null
    Write-LauncherLog "$Label started: $Exe"
}

Write-LauncherLog 'FXJEFE autostart begins'
Start-Mt5Terminal $Primary 'Eightcap MT5 (primary)'
Start-Sleep -Seconds 20
Start-Mt5Terminal $Secondary 'FTMO MT5 (secondary)'
Start-Sleep -Seconds 20

# Record which account the primary terminal is on (read-only attach; no login data passed).
$probe = "import MetaTrader5 as m; ok = m.initialize(path=r'$Primary', timeout=60000); " +
         "a = m.account_info() if ok else None; t = m.terminal_info() if ok else None; " +
         "print('primary attach=%s login=%s server=%s algo_trading=%s' % (ok, getattr(a, 'login', None), " +
         "getattr(a, 'server', None), getattr(t, 'trade_allowed', None))); m.shutdown()"
$result = & $Python -I -c $probe 2>&1 | Out-String
Write-LauncherLog $result.Trim()

$env:FXJEFE_CONFIG = Join-Path $Code 'config.json'
while ($true) {
    $busy = Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue
    if ($busy) {
        Write-LauncherLog "port $Port already served by pid $($busy[0].OwningProcess); checking again in 60 s"
        Start-Sleep -Seconds 60
        continue
    }
    # -NoNewWindow: the server prints into this open window, never a hidden one.
    $proc = Start-Process -FilePath $Python -WorkingDirectory $Code -NoNewWindow -PassThru `
        -ArgumentList @($Server, '--project-dir', $Project, '--host', '127.0.0.1', '--port', "$Port")
    Set-Content -Path (Join-Path $LogDir "golden_$Port.pid") -Value $proc.Id
    Write-LauncherLog "golden server started pid $($proc.Id) on 127.0.0.1:$Port"
    $proc.WaitForExit()
    Write-LauncherLog "golden server exited (code $($proc.ExitCode)); restarting in 10 s"
    Start-Sleep -Seconds 10
}
