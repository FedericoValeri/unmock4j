<#
.SYNOPSIS
    Checks a participant's unmock-<UnitTest>.zip (made by pack-gen.ps1): copies its modified\*.java
    into the cloned target project, compiles them and runs the tests.

.DESCRIPTION
    Thin wrapper around "check-gen.ps1 -RunTests". Undo the copy with "check-gen.ps1 -Repo <dir> -Clean".
    -UnitTest defaults to src\main\resources\prompts\readyToUse\human\*-<UnitTest>\UNIT.txt.

.EXAMPLE
    .\scripts\check-participant.ps1 -Zip C:\Downloads\unmock-LoginControllerTest.zip -Repo C:\repos\dolphinscheduler
#>
param(
    [Parameter(Mandatory = $true)][string]$Zip,
    [Parameter(Mandatory = $true)][string]$Repo,
    [string]$UnitTest,
    [string]$Module,
    [string]$JavaHome,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Zip = (Resolve-Path $Zip).Path

if (-not $UnitTest) {
    $testClass = [IO.Path]::GetFileNameWithoutExtension($Zip) -replace '^unmock-', ''
    $found = @(Get-ChildItem -Path (Join-Path $root 'src\main\resources\prompts\readyToUse\human') -Directory -Filter "*-$testClass" |
            ForEach-Object { Join-Path $_.FullName 'UNIT.txt' } | Where-Object { Test-Path $_ })
    if ($found.Count -eq 0) { throw "No readyToUse input for $testClass. Pass -UnitTest <UNIT.txt>." }
    $UnitTest = $found[-1]
}

$stage = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
try {
    Expand-Archive -Path $Zip -DestinationPath $stage
    $files = @(Get-ChildItem -Path (Join-Path $stage 'modified') -Recurse -Filter *.java -File -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) { throw "$Zip has no .java file in modified\." }

    # check-gen expects <GenDir>\<package path>\*.java
    $m = [regex]::Match((Get-Content -Raw $files[0].FullName), '(?m)^\s*package\s+([\w.]+)\s*;')
    if (-not $m.Success) { throw "No package declaration in $($files[0].FullName)" }
    $gen = Join-Path $stage 'gen'
    $pkgDir = Join-Path $gen $m.Groups[1].Value.Replace('.', '\')
    New-Item -ItemType Directory -Force -Path $pkgDir | Out-Null
    $files | Copy-Item -Destination $pkgDir

    $checkArgs = @{ Repo = $Repo; UnitTest = $UnitTest; GenDir = $gen; RunTests = $true; DryRun = $DryRun }
    if ($Module) { $checkArgs.Module = $Module }
    if ($JavaHome) { $checkArgs.JavaHome = $JavaHome }
    & (Join-Path $PSScriptRoot 'check-gen.ps1') @checkArgs
    $exitCode = $LASTEXITCODE
} finally {
    Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
}
exit $exitCode
