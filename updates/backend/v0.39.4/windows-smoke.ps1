$ErrorActionPreference = 'Stop'
$env:COURTLINE_TEST_STORAGE = Join-Path $env:RUNNER_TEMP 'courtline-settings'
$env:COURTLINE_STATS_PORT = '18100'
$env:COURTLINE_SECURE_NETWORK = '0'
$address = 'http://127.0.0.1:18100'
$installDir = Join-Path $env:RUNNER_TEMP 'CourtLineInstalled'
function Install-Build($installer) {
    $process = Start-Process -FilePath (Resolve-Path $installer) -ArgumentList '/S',"/D=$installDir" -Wait -PassThru
    if ($process.ExitCode -ne 0) { throw "Installer exit code $($process.ExitCode)" }
}
function Start-Backend {
    $candidates = @((Join-Path $installDir 'CourtLineBackend.exe'))
    foreach ($parent in @("$env:LOCALAPPDATA\Programs","$env:ProgramFiles")) {
        if (Test-Path $parent) {
            $candidates += @(Get-ChildItem -Path "$parent\*CourtLine*\CourtLineBackend.exe" -ErrorAction SilentlyContinue | ForEach-Object FullName)
        }
    }
    $exe = $candidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if (!$exe) { throw 'Installed CourtLineBackend.exe was not found.' }
    if (!(Get-Process CourtLineBackend -ErrorAction SilentlyContinue)) { Start-Process $exe }
    foreach ($attempt in 1..60) {
        try { $state = Invoke-RestMethod "$address/api/local" -TimeoutSec 2; if ($state.token) { return $state } } catch {}
        Start-Sleep -Seconds 1
    }
    throw 'Installed Backend did not open its dashboard.'
}
function Stop-Backend {
    Get-Process CourtLineBackend -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep 2
}
function Set-Theme($state,$theme) {
    $value = Invoke-RestMethod "$address/api/appearance" -Method Post -Headers @{'X-Courtline-Key'=$state.token} -ContentType 'application/json' -Body (@{theme=$theme} | ConvertTo-Json -Compress)
    if ($value.theme -ne $theme) { throw "Could not save $theme" }
}
Install-Build 'CourtLine-Backend-0.39.3-Setup.exe'
$old = Start-Backend
Set-Theme $old 'purple'
Stop-Backend
Install-Build 'CourtLine-Backend-0.39.4-Setup.exe'
$new = Start-Backend
if ($new.appearance.theme -ne 'purple' -or $new.computer.id -ne $old.computer.id) { throw 'Upgrade changed the prior theme or computer identity.' }
$dashboard = (Invoke-WebRequest $address).Content
if (!$dashboard.Contains('<option value="dark-neon">Dark Neon</option>')) { throw 'Missing Dark Neon theme in the installed app.' }
Set-Theme $new 'dark-neon'
Stop-Backend
$reopened = Start-Backend
if ($reopened.appearance.theme -ne 'dark-neon') { throw 'Theme did not survive app restart.' }
Stop-Backend
Write-Host 'Windows in-place upgrade, theme selection and restart verified.'
