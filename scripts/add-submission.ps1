<#
.SYNOPSIS
    Appends one row to the Submissions sheet of docs\unmockRunModifications.xlsx (needs Excel).

.DESCRIPTION
    Called by check-participant.ps1 and check-participant.sh. -Row is a UTF-8 file with one
    tab-separated line: Participant, Project, Unit test, Zip, Module, Test classes, Compiles,
    Runs, Passes, First error, Runnable copy, Passes after fixes, Categories, Notes.
    "Categories needed" (column M) and "# modifications" (column N) are formulas and are not written.
#>
param(
    [Parameter(Mandatory = $true)][string]$Xlsx,
    [Parameter(Mandatory = $true)][string]$Row
)

$ErrorActionPreference = 'Stop'
$values = (Get-Content -Raw -Encoding UTF8 $Row).TrimEnd("`r", "`n") -split "`t"
$columns = @(1..12) + 0 + 15   # A..L, 0 = skip Categories (M is a formula), then O (Notes)

$xl = New-Object -ComObject Excel.Application
$xl.Visible = $false; $xl.DisplayAlerts = $false
try {
    $wb = $xl.Workbooks.Open((Resolve-Path $Xlsx).Path)
    if ($wb.ReadOnly) { $wb.Close($false); throw "$Xlsx is open in Excel: close it and rerun." }
    $ws = $wb.Worksheets.Item('Submissions')
    $r = 2
    while ($ws.Cells.Item($r, 2).Value2 -or $ws.Cells.Item($r, 3).Value2) { $r++ }   # first row without project and unit test
    for ($i = 0; $i -lt $columns.Count -and $i -lt $values.Count; $i++) {
        if ($values[$i] -and $columns[$i]) { $ws.Cells.Item($r, $columns[$i]).Value2 = $values[$i] }
    }
    $wb.Save()
    $wb.Close($false)
    Write-Host "Report    : added row $r to Submissions in $Xlsx"
} finally {
    $xl.Quit()
    [Runtime.InteropServices.Marshal]::ReleaseComObject($xl) | Out-Null
}
