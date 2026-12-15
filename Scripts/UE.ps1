param(
    [ValidateSet('Check','Build','Run','Package')]
    [string]$Action='Check',
    [string]$EngineRoot=$env:UE_ROOT
)
$ErrorActionPreference='Stop'
$Root=Split-Path $PSScriptRoot -Parent
$Project=Join-Path $Root 'RiftOps.uproject'
if (!$EngineRoot) {
    $EngineRoot=(Get-ItemProperty 'HKLM:\SOFTWARE\EpicGames\Unreal Engine\5.6' -ErrorAction SilentlyContinue).InstalledDirectory
}
if (!$EngineRoot) { $EngineRoot='C:\Program Files\Epic Games\UE_5.6' }
$Batch=Join-Path $EngineRoot 'Engine\Build\BatchFiles'
$Build=Join-Path $Batch 'Build.bat'
$Uat=Join-Path $Batch 'RunUAT.bat'
$Editor=Join-Path $EngineRoot 'Engine\Binaries\Win64\UnrealEditor.exe'
$Version=Join-Path $EngineRoot 'Engine\Build\Build.version'
foreach ($File in $Project,$Build,$Uat,$Editor,$Version) {
    if (!(Test-Path -LiteralPath $File -PathType Leaf)) { throw "Missing $File. Set UE_ROOT to the UE 5.6 installation folder." }
}
$Info=Get-Content -Raw $Version | ConvertFrom-Json
if ($Info.MajorVersion -ne 5 -or $Info.MinorVersion -ne 6) { throw 'Expected Unreal 5.6.x' }
Write-Host "Found Unreal 5.6.$($Info.PatchVersion) at $EngineRoot"
if ($Action -eq 'Check') { return }
& $Build RiftOpsEditor Win64 Development "-Project=$Project" -WaitMutex
if ($LASTEXITCODE -ne 0) { throw "Editor target failed ($LASTEXITCODE)" }
if ($Action -eq 'Run') {
    & $Editor $Project -game -windowed -ResX=1920 -ResY=1080 -log
} elseif ($Action -eq 'Package') {
    $Output=Join-Path $Root 'Dist'
    & $Uat BuildCookRun "-project=$Project" -noP4 -platform=Win64 -clientconfig=Development -build -cook -map=/Engine/Maps/Entry -stage -pak -archive "-archivedirectory=$Output" -utf8output
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed ($LASTEXITCODE)" }
    if (!(Get-ChildItem -LiteralPath $Output -Recurse -Filter RiftOps.exe)) { throw 'Missing packaged executable' }
    Write-Host "Archive: $Output"
}
