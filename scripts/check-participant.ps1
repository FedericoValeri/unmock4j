<#
.SYNOPSIS
    Checks a participant's unmock-<UnitTest>.zip (made by pack-gen.ps1): copies its modified\*.java
    into the cloned target project, compiles them, runs the tests and adds a row to the report.

.DESCRIPTION
    Thin wrapper around "check-gen.ps1 -RunTests". Undo the copy with "check-gen.ps1 -Repo <dir> -Clean".
    -UnitTest defaults to src\main\resources\prompts\readyToUse\human\*-<UnitTest>\UNIT.txt.
    The result (compiles / runs / passes, first error) is read from the module's surefire XML reports
    and appended to the Submissions sheet of -Report (default docs\unmockRunModifications.xlsx).
    "Runs = No" means a test ended with an exception (surefire error), "Passes = No" also covers
    assertion failures. -NoReport skips the report.

.EXAMPLE
    .\scripts\check-participant.ps1 -Zip C:\Downloads\unmock-LoginControllerTest.zip -Repo C:\repos\dolphinscheduler -Participant P03
#>
param(
    [Parameter(Mandatory = $true)][string]$Zip,
    [Parameter(Mandatory = $true)][string]$Repo,
    [string]$Participant,
    [string]$UnitTest,
    [string]$Module,
    [string]$JavaHome,
    [string]$Report,
    [switch]$NoReport,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$Zip = (Resolve-Path $Zip).Path
if (-not $Report) { $Report = Join-Path $root 'docs\unmockRunModifications.xlsx' }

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
    $package = $m.Groups[1].Value
    $gen = Join-Path $stage 'gen'
    $pkgDir = Join-Path $gen $package.Replace('.', '\')
    New-Item -ItemType Directory -Force -Path $pkgDir | Out-Null
    $files | Copy-Item -Destination $pkgDir

    $checkArgs = @{ Repo = $Repo; UnitTest = $UnitTest; GenDir = $gen; RunTests = $true; DryRun = $DryRun }
    if ($Module) { $checkArgs.Module = $Module }
    if ($JavaHome) { $checkArgs.JavaHome = $JavaHome }
    $start = Get-Date
    # 6>&1: keep check-gen's Write-Host lines (Unit test, Module, Target, compile errors) to read them below
    & (Join-Path $PSScriptRoot 'check-gen.ps1') @checkArgs 6>&1 | Tee-Object -Variable checkOut | Out-Host
    $exitCode = $LASTEXITCODE
} finally {
    Remove-Item -Recurse -Force $stage -ErrorAction SilentlyContinue
}
if ($DryRun -or $NoReport) { exit $exitCode }

# --- Result for the report -----------------------------------------------------------------
$lines = @($checkOut | ForEach-Object { "$_" })
$field = { param($name) ($lines | Where-Object { $_ -match "^$name\s*: " } | Select-Object -First 1) -replace "^$name\s*: ", '' }
$moduleDir = (& $field 'Target') -replace '[\\/]src[\\/]test[\\/]java[\\/].*$', ''
$testNames = @($files | ForEach-Object { $_.BaseName } | Where-Object { $_ -notmatch '_(Empty)?Proxy$' })

$compiles = ''; $runs = ''; $passes = ''; $firstError = ''; $notes = ''
if ($lines -contains 'Compile errors in generated files:') {
    $compiles = 'No'; $runs = 'n/a'; $passes = 'n/a'
    $firstError = ($lines | Where-Object { $_ -match '\[ERROR\]' } | Select-Object -First 1).Trim()
} else {
    # Reports older than this run come from an earlier build: the module was not rebuilt
    $xmls = @($testNames | ForEach-Object { Join-Path $moduleDir "target\surefire-reports\TEST-$package.$_.xml" } |
            Where-Object { (Test-Path $_) -and (Get-Item $_).LastWriteTime -ge $start })
    if ($xmls.Count -eq 0) {
        $notes = "No surefire report: the build failed before the tests ran (mvn exit $exitCode), see the console."
    } else {
        $tests = 0; $errors = 0; $failures = 0
        foreach ($x in $xmls) {
            $suite = ([xml](Get-Content -Raw -Encoding UTF8 $x)).testsuite
            $tests += [int]$suite.tests; $errors += [int]$suite.errors; $failures += [int]$suite.failures
            if (-not $firstError) {
                $bad = $suite.testcase | ForEach-Object { $_.error; $_.failure } | Where-Object { $_ } | Select-Object -First 1
                if ($bad) { $firstError = "$($bad.type): $($bad.message)" }
            }
        }
        $compiles = 'Yes'
        $runs = if ($errors -eq 0) { 'Yes' } else { 'No' }
        $passes = if ($tests -gt 0 -and $errors + $failures -eq 0) { 'Yes' } else { 'No' }
        $notes = "Tests run: $tests, Failures: $failures, Errors: $errors"
    }
}
if ($firstError.Length -gt 300) { $firstError = $firstError.Substring(0, 300) + '...' }

$row = @($Participant, (Split-Path -Leaf (Resolve-Path $Repo).Path), (& $field 'Unit test'), (Split-Path -Leaf $Zip),
    ((& $field 'Module') -replace '^\(root\)$', ''), ($testNames -join ', '), $compiles, $runs, $passes, $firstError,
    '', '', '', $notes) | ForEach-Object { "$_" -replace '[\t\r\n]+', ' ' }
$tsv = $row -join "`t"
Write-Host ""
if (Test-Path $Report) {
    $rowFile = [IO.Path]::GetTempFileName()
    try {
        [IO.File]::WriteAllText($rowFile, $tsv, [Text.UTF8Encoding]::new($false))
        & (Join-Path $PSScriptRoot 'add-submission.ps1') -Xlsx $Report -Row $rowFile
    } catch {
        Write-Warning "Could not write the report: $_"
        Write-Host "Row to paste into Submissions:`n$tsv"
    } finally { Remove-Item $rowFile -ErrorAction SilentlyContinue }
} else {
    Write-Warning "$Report not found."
    Write-Host "Row to paste into Submissions:`n$tsv"
}
exit $exitCode
