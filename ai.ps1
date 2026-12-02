param([string]$Cmd = "status", [string]$Arg = "", [string]$Arg2 = "", [switch]$NoLocal)
$Root = "F:/Users/ilaza/Python/AItool"
$Strata = "F:/Users/ilaza/Python/strata"   # EDIT: the folder where Strata is installed
$Lite = "$Root/.venv/Scripts/litellm.exe"
$env:PYTHONUTF8 = "1"
Remove-Item Env:DATABASE_URL -ErrorAction SilentlyContinue

function Test-Port($p) { try { $c = New-Object Net.Sockets.TcpClient; $c.Connect("127.0.0.1", $p); $c.Close(); $true } catch { $false } }
function Wait-Port($p, $sec) { $end = (Get-Date).AddSeconds($sec); while ((Get-Date) -lt $end) { if (Test-Port $p) { return $true }; Start-Sleep 3 }; $false }
function Stop-Port($p) { Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue | ForEach-Object { taskkill /PID $_.OwningProcess /T /F | Out-Null } }
function Read-Secret($label) { $s = Read-Host $label -AsSecureString; [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)) }

foreach ($k in "ANTHROPIC_API_KEY", "DEEPSEEK_API_KEY", "LITELLM_MASTER_KEY") {
  $v = [Environment]::GetEnvironmentVariable($k, "User"); if ($v) { Set-Item "env:$k" $v }
}

switch ($Cmd) {
  "start" {   # ai start [project-folder] [-NoLocal]
    if (-not $NoLocal -and -not (Test-Port 8080)) { Start-Process "$Strata/START-HERE.bat" -WorkingDirectory $Strata -WindowStyle Minimized }
    if (-not (Test-Port 4000)) { Start-Process "$Root/.venv/Scripts/python.exe" -ArgumentList "-m", "litellm.proxy.proxy_cli", "--config", "`"$Root/config.yaml`"", "--host", "127.0.0.1", "--port", "4000" -WorkingDirectory $Root -WindowStyle Minimized }
    if (-not (Wait-Port 4000 120)) { Write-Host "LiteLLM did not start. Run by hand to see the error: $Lite --config $Root/config.yaml" -ForegroundColor Red; break }
    if ($Arg) { code $Arg }
    & $PSCommandPath status
    if (-not $NoLocal -and -not (Test-Port 8080)) { Write-Host "Strata is still loading. Until :8080 is UP, 'local' falls back to DeepSeek." }
  }
  "stop" { Stop-Port 4000; Stop-Port 8080; "Stopped." }
  "status" {
    "LiteLLM :4000  " + $(if (Test-Port 4000) { "UP" } else { "down" })
    "Strata  :8080  " + $(if (Test-Port 8080) { "UP" } else { "down" })
    "Cap: " + $(if (Test-Path "$Root/max_tier.txt") { Get-Content "$Root/max_tier.txt" } else { "none" })
    $os = Get-CimInstance Win32_OperatingSystem
    "Free RAM: {0:N1} GB of {1:N1} GB" -f ($os.FreePhysicalMemory / 1MB), ($os.TotalVisibleMemorySize / 1MB)
  }
  "keys" {    # saves keys as user environment variables, copies the LiteLLM key to the clipboard
    foreach ($k in "ANTHROPIC_API_KEY", "DEEPSEEK_API_KEY") { $v = Read-Secret "$k (Enter to keep current)"; if ($v) { [Environment]::SetEnvironmentVariable($k, $v, "User") } }
    if (-not [Environment]::GetEnvironmentVariable("LITELLM_MASTER_KEY", "User")) { [Environment]::SetEnvironmentVariable("LITELLM_MASTER_KEY", "sk-" + [guid]::NewGuid().ToString("N"), "User") }
    Set-Clipboard ([Environment]::GetEnvironmentVariable("LITELLM_MASTER_KEY", "User"))
    "Saved. The LiteLLM key is on your clipboard (paste it into VS Code)."
  }
  "cap" {     # ai cap mid  |  ai cap off
    if ($Arg -in "local", "mid", "strong", "top") { Set-Content "$Root/max_tier.txt" $Arg; "Max tier: $Arg" }
    else { Remove-Item "$Root/max_tier.txt" -ErrorAction SilentlyContinue; "Cap removed" }
  }
  "log" { Get-Content "$Root/router.log" -Tail 20 -Wait }
  "task" {    # ai task specs/001-x/tasks.md T-004 -> copies "/sdd-implement T-004 !<tier>"
    $block = [regex]::Match((Get-Content $Arg -Raw), "(?ms)^## ${Arg2}:.*?(?=^## T-|\z)").Value
    $tier = [regex]::Match($block, "(?m)^- tier:\s*(\w+)").Groups[1].Value
    if (-not $tier) { Write-Host "Task $Arg2 not found or has no tier" -ForegroundColor Red; break }
    Set-Clipboard "/sdd-implement $Arg2 !$tier"
    "Copied: /sdd-implement $Arg2 !$tier"
  }
  "test" {
    $cases = @("!local reply OK", "!mid reply OK", "!strong reply OK", "!spec reply OK", "- tier: local`nreply OK", "please rename the variable x to count")
    foreach ($c in $cases) {
      $body = @{ model = "auto"; max_tokens = 16; messages = @(@{ role = "user"; content = $c }) } | ConvertTo-Json -Depth 5
      $label = ($c -replace "`n", " ")
      try {
        $r = Invoke-RestMethod "http://localhost:4000/v1/chat/completions" -Method Post -ContentType "application/json" -Headers @{ Authorization = "Bearer $env:LITELLM_MASTER_KEY" } -Body $body -TimeoutSec 600
        "{0,-42} -> {1}" -f $label, $r.model
      } catch { "{0,-42} -> ERROR {1}" -f $label, $_.Exception.Message }
    }
    Get-Content "$Root/router.log" -Tail $cases.Count
  }
  default { "Usage: ai start [folder] [-NoLocal] | stop | status | keys | cap <tier|off> | test | log | task <tasks.md> <T-id>" }
}