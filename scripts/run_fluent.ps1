# Run one Fluent journal in batch mode with a time limit.
# On timeout only this run's process tree is stopped (other Fluent jobs are never touched).
#   -Priority : BelowNormal (default), Normal, AboveNormal, High
#   -Extra    : extra launcher options without the leading dash, e.g. "gpu"
param([string]$Journal, [int]$Cores = 1, [int]$TimeoutSec = 600, [string]$Priority = 'BelowNormal', [string]$Extra = '',
      [string]$Fluent = 'C:\Program Files\ANSYS Inc\v261\fluent\ntbin\win64\fluent.exe')
$Journal = (Resolve-Path $Journal).Path
$dir = Split-Path -Parent $Journal
$start = Get-Date
$args2 = @('2ddp', '-g', "-t$Cores")
if ($Extra) { $args2 += ($Extra -split ' ' | Where-Object { $_ } | ForEach-Object { '-' + $_.TrimStart('-') }) }
$args2 += @('-i', "`"$Journal`"")
$p = Start-Process -FilePath $Fluent -ArgumentList $args2 -WorkingDirectory $dir -PassThru -WindowStyle Hidden

function Get-Tree([int]$id) {
  $all = Get-CimInstance Win32_Process
  $ids = New-Object System.Collections.Generic.List[int]; $ids.Add($id)
  $grew = $true
  while ($grew) {
    $grew = $false
    foreach ($q in $all) { if ($ids.Contains([int]$q.ParentProcessId) -and -not $ids.Contains([int]$q.ProcessId)) { $ids.Add([int]$q.ProcessId); $grew = $true } }
  }
  # Fluent's cortex (cx*.exe) is not always a child of the launcher, but its command line holds this journal's path.
  # Add those processes and all their descendants. Never add processes just because they started later:
  # with several runs in parallel that would catch other runs (bug found 1 Dec 2026).
  $jn = [IO.Path]::GetFileName($Journal)
  foreach ($q in $all) { if ($q.CommandLine -and $q.CommandLine.Contains($jn) -and -not $ids.Contains([int]$q.ProcessId)) { $ids.Add([int]$q.ProcessId) } }
  $grew = $true
  while ($grew) {
    $grew = $false
    foreach ($q in $all) { if ($ids.Contains([int]$q.ParentProcessId) -and -not $ids.Contains([int]$q.ProcessId)) { $ids.Add([int]$q.ProcessId); $grew = $true } }
  }
  return $ids
}

Start-Sleep -Seconds 20
foreach ($i in (Get-Tree $p.Id)) { try { (Get-Process -Id $i -ErrorAction Stop).PriorityClass = $Priority } catch {} }
Start-Sleep -Seconds 20
foreach ($i in (Get-Tree $p.Id)) { try { (Get-Process -Id $i -ErrorAction Stop).PriorityClass = $Priority } catch {} }
if (-not $p.WaitForExit([Math]::Max(1, $TimeoutSec - 40) * 1000)) {
  "TIMEOUT after $TimeoutSec s - stopping this run only"
  foreach ($i in (Get-Tree $p.Id)) { Stop-Process -Id $i -Force -ErrorAction SilentlyContinue }
}
"elapsed s: " + [Math]::Round(((Get-Date) - $start).TotalSeconds)
Get-ChildItem $dir -Filter 'cleanup-fluent-*.bat' | Where-Object { $_.LastWriteTime -ge $start } | Remove-Item -ErrorAction SilentlyContinue

