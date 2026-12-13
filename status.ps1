# Shows the headless review/research sessions (sub-<p>-<id>-<review|research>-<n>) that are running right now:
# which command, which task, for how long, and whether anything is moving. Read-only: it starts and stops nothing.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File <agent-kit>/status.ps1 [-Project <dir>] [-SampleSeconds 2]
#   -Project        also lists the reports finished in the last 24 hours under <dir>/handoff (default: the current folder)
#   -SampleSeconds  how long to watch CPU and I/O of each session before judging "moving" (0 = skip)
# Sessions are found by their command line (the start sentence names handoff/<stem>.md), so sessions of every project
# on this PC are listed. Workers and designers run in terminals of their own and are not listed here.
param(
    [string]$Project = '',
    [int]$SampleSeconds = 2
)
$ErrorActionPreference = 'Stop'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8; $OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
$isWinHost = ($env:OS -eq 'Windows_NT') -or ([System.Environment]::OSVersion.Platform -eq 'Win32NT')
$stemRx = [regex]'(?i)handoff[\\/](sub-[a-z0-9_.-]+-(?:review|research)-\d+)\.md'
# Test hook: a JSON file { nowMs, first: [...], second: [...] } replaces the live process list (see status.test.mjs).
# Times are Unix milliseconds so that no date parsing depends on the PowerShell edition.
$fixture = $null
if ($env:AGENTKIT_STATUS_SNAPSHOTS) { $fixture = [IO.File]::ReadAllText($env:AGENTKIT_STATUS_SNAPSHOTS) | ConvertFrom-Json }
function ConvertFrom-UnixMs($ms) { return [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$ms).LocalDateTime }
$now = if ($fixture) { ConvertFrom-UnixMs $fixture.nowMs } else { Get-Date }

function New-Proc($id, $parent, $name, $cmd, $start, $cpuMs, $io) {
    [pscustomobject]@{ Id = [int]$id; Parent = [int]$parent; Name = [string]$name; Cmd = [string]$cmd; Start = $start; CpuMs = [double]$cpuMs; Io = [double]$io }
}

function Get-ProcSnapshot([string]$which) {
    $list = New-Object System.Collections.Generic.List[object]
    if ($fixture) {
        foreach ($p in @($fixture.$which)) { $list.Add((New-Proc $p.Id $p.Parent $p.Name $p.Cmd (ConvertFrom-UnixMs $p.StartMs) $p.CpuMs $p.Io)) }
        return $list
    }
    if ($isWinHost) {
        foreach ($p in Get-CimInstance Win32_Process) {
            if (-not $p.CommandLine) { continue }
            $cpu = ([double]$p.KernelModeTime + [double]$p.UserModeTime) / 10000
            $io = [double]$p.ReadTransferCount + [double]$p.WriteTransferCount + [double]$p.OtherTransferCount
            $list.Add((New-Proc $p.ProcessId $p.ParentProcessId $p.Name $p.CommandLine $p.CreationDate $cpu $io))
        }
        return $list
    }
    foreach ($line in (& ps -eo 'pid=,ppid=,etimes=,comm=,args=')) {
        if ($line -notmatch '^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(.*)$') { continue }
        $procId = [int]$Matches[1]; $cpu = -1; $io = -1
        try {
            $ioText = [IO.File]::ReadAllText("/proc/$procId/io")
            $io = 0; foreach ($m in [regex]::Matches($ioText, '(?m)^(?:rchar|wchar):\s*(\d+)')) { $io += [double]$m.Groups[1].Value }
        } catch {}
        $list.Add((New-Proc $procId $Matches[2] $Matches[4] $Matches[5] ($now.AddSeconds(-[int]$Matches[3])) $cpu $io))
    }
    return $list
}

function Get-AgentTool($p) {
    $n = ([IO.Path]::GetFileNameWithoutExtension($p.Name)).ToLowerInvariant()
    if ($n -eq 'agy' -or $n -eq 'antigravity') { return 'agy' }
    if ($n -eq 'codex') { return 'codex' }
    if ($n -eq 'claude') { return 'claude' }
    if ($n -eq 'node' -and $p.Cmd -match '(?i)claude') { return 'claude' }
    return ''
}

function Get-TreeIds($snapshot, [int]$rootId) {
    $kids = @{}
    foreach ($p in $snapshot) { if (-not $kids.ContainsKey($p.Parent)) { $kids[$p.Parent] = New-Object System.Collections.Generic.List[int] }; $kids[$p.Parent].Add($p.Id) }
    $seen = New-Object System.Collections.Generic.HashSet[int]
    $queue = New-Object System.Collections.Generic.Queue[int]
    $queue.Enqueue($rootId)
    while ($queue.Count) {
        $cur = $queue.Dequeue()
        if (-not $seen.Add($cur)) { continue }
        if ($kids.ContainsKey($cur)) { foreach ($k in $kids[$cur]) { $queue.Enqueue($k) } }
    }
    return $seen
}

function Format-Span([double]$seconds) {
    $s = [int][math]::Max(0, [math]::Round($seconds))
    if ($s -lt 60) { return "${s}초" }
    if ($s -lt 3600) { return "$([int][math]::Floor($s / 60))분 $($s % 60)초" }
    return "$([int][math]::Floor($s / 3600))시간 $([int][math]::Floor(($s % 3600) / 60))분"
}

function Get-FirstLine([string]$path) {
    try { $l = @(Get-Content -LiteralPath $path -TotalCount 1 -Encoding UTF8); if ($l.Count) { return ([string]$l[0]).TrimStart([char]0xFEFF).Trim() } } catch {}
    return ''
}

$projectDir = ''
if ($Project) { $projectDir = (Resolve-Path -LiteralPath $Project).Path }
elseif (Test-Path -LiteralPath (Join-Path (Get-Location).Path 'handoff') -PathType Container) { $projectDir = (Get-Location).Path }

# ---- running sessions -------------------------------------------------------------------------------------------------
$first = Get-ProcSnapshot 'first'
$sessions = @{}
foreach ($p in $first) {
    $tool = Get-AgentTool $p
    if (-not $tool) { continue }
    $m = $stemRx.Match($p.Cmd)
    if (-not $m.Success) { continue }
    $stem = $m.Groups[1].Value.ToLowerInvariant()
    # One session shows up as several processes (the CLI and its helpers): keep the one that started first.
    if (-not $sessions.ContainsKey($stem) -or $p.Start -lt $sessions[$stem].Proc.Start) { $sessions[$stem] = @{ Stem = $stem; Tool = $tool; Proc = $p } }
}
$running = @($sessions.Values | Sort-Object { $_.Proc.Start })
$sampled = ($running.Count -gt 0) -and ($SampleSeconds -gt 0)
if ($sampled -and -not $fixture) { Start-Sleep -Seconds $SampleSeconds }
$secondById = @{}
if ($sampled) { foreach ($p in (Get-ProcSnapshot 'second')) { $secondById[$p.Id] = $p } }

if (-not $running.Count) { Write-Output '실행 중인 검토·조사 세션: 없음' }
else { Write-Output "실행 중인 검토·조사 세션: $($running.Count)개" }

$n = 0
foreach ($s in $running) {
    $n++
    $p = $s.Proc
    $model = ''
    if ($p.Cmd -match '(?:--model|\s-m)[ =]+["'']?([^\s"'']+)') { $model = ' ' + $Matches[1] }
    $elapsed = ($now - $p.Start).TotalSeconds
    Write-Output ''
    Write-Output "[$n] $($s.Stem) | $($s.Tool)$model | PID $($p.Id) | $(Format-Span $elapsed)째"

    # task: the file named in the start sentence
    $taskFile = ''
    $tm = [regex]::Match($p.Cmd, '(?i)Read\s+["'']?(.*?handoff[\\/]' + [regex]::Escape($s.Stem) + '\.md)')
    if ($tm.Success) {
        $cand = $tm.Groups[1].Value
        if ([IO.Path]::IsPathRooted($cand)) { $taskFile = $cand }
        else {
            $bases = @()
            if (-not $isWinHost) { try { $bases += (Get-Item -LiteralPath "/proc/$($p.Id)/cwd").Target } catch {} }
            if ($projectDir) { $bases += $projectDir }
            foreach ($b in $bases) { if ($b -and (Test-Path -LiteralPath (Join-Path $b $cand) -PathType Leaf)) { $taskFile = Join-Path $b $cand; break } }
        }
    }
    $handoffDir = ''
    if ($taskFile -and (Test-Path -LiteralPath $taskFile -PathType Leaf)) {
        $handoffDir = Split-Path -Parent $taskFile
        $title = (Get-FirstLine $taskFile) -replace '^#\s*', ''
        $purpose = ''
        foreach ($l in @(Get-Content -LiteralPath $taskFile -TotalCount 6 -Encoding UTF8)) { if ($l -match '^\s*-\s*목적:\s*(.+)$') { $purpose = $Matches[1].Trim(); break } }
        Write-Output ("    일:   $title" + $(if ($purpose) { " — $purpose" } else { '' }))
    } else {
        Write-Output '    일:   작업 파일을 찾지 못함(시작 문장이 상대경로다. 그 프로젝트 폴더에서 실행하거나 -Project를 준다)'
    }
    Write-Output "    명령: $(($p.Cmd -replace '\s+', ' ').Trim())"

    # files the session writes: log (Antigravity), report, its own folder
    $lastWrite = $null
    $notes = @()
    if ($handoffDir) {
        $log = Join-Path $handoffDir "$($s.Stem).log"
        if (Test-Path -LiteralPath $log -PathType Leaf) {
            $t = (Get-Item -LiteralPath $log).LastWriteTime
            $notes += "로그 $(Format-Span ($now - $t).TotalSeconds) 전"
            $lastWrite = $t
        }
        # A report older than the process belongs to an earlier run of the same name.
        $reports = @((Join-Path $handoffDir "$($s.Stem)-report.md"), (Join-Path (Join-Path $handoffDir $s.Stem) "$($s.Stem)-report.md")) |
            Where-Object { (Test-Path -LiteralPath $_ -PathType Leaf) -and (Get-Item -LiteralPath $_).LastWriteTime -ge $p.Start }
        if (@($reports).Count) {
            $t = (Get-Item -LiteralPath @($reports)[0]).LastWriteTime
            $notes += "보고서 $(Format-Span ($now - $t).TotalSeconds) 전에 씀"
            if (-not $lastWrite -or $t -gt $lastWrite) { $lastWrite = $t }
        } else { $notes += '보고서 아직 없음' }
        Write-Output "    기록: $($notes -join ', ')"
    }

    # movement: CPU time and I/O of the session's process tree over the sample
    $cpuDelta = -1.0; $ioDelta = -1.0
    if ($sampled) {
        $cpuDelta = 0.0; $ioDelta = 0.0
        foreach ($id in (Get-TreeIds $first $p.Id)) {
            if (-not $secondById.ContainsKey($id)) { continue }
            $a = $first | Where-Object { $_.Id -eq $id } | Select-Object -First 1
            $b = $secondById[$id]
            if ($a.CpuMs -ge 0 -and $b.CpuMs -ge $a.CpuMs) { $cpuDelta += ($b.CpuMs - $a.CpuMs) }
            if ($a.Io -ge 0 -and $b.Io -ge $a.Io) { $ioDelta += ($b.Io - $a.Io) }
        }
    }
    $gone = $sampled -and -not $secondById.ContainsKey($p.Id)
    $sinceWrite = if ($lastWrite) { ($now - $lastWrite).TotalSeconds } else { $elapsed }
    $sample = if ($cpuDelta -ge 0) { "CPU $([math]::Round($cpuDelta / 1000, 2))초, 입출력 $([math]::Round($ioDelta / 1024))KB" } else { '' }
    if ($gone) { Write-Output '    상태: 방금 끝남' }
    elseif ($cpuDelta -ge 50 -or $ioDelta -ge 4096) { Write-Output "    상태: 움직이는 중 (확인하는 동안 $sample)" }
    elseif ($sinceWrite -lt 90) { Write-Output ("    상태: 진행 중으로 보임 (기록이 $(Format-Span $sinceWrite) 전" + $(if ($sample) { ", 확인하는 동안 $sample" } else { '' }) + ')') }
    else { Write-Output ("    상태: 조용함 — $(Format-Span $sinceWrite) 동안 기록이 없음" + $(if ($sample) { ", 확인하는 동안 $sample" } else { '' }) + '. 모델 응답을 기다리는 중일 수 있다. 조금 뒤에 다시 본다') }
}

# ---- reports finished in the last 24 hours (one project) ---------------------------------------------------------------
if ($projectDir) {
    $h = Join-Path $projectDir 'handoff'
    $found = @()
    if (Test-Path -LiteralPath $h -PathType Container) {
        $found += @(Get-ChildItem -LiteralPath $h -File -Filter 'sub-*-report.md' -ErrorAction SilentlyContinue)
        foreach ($d in @(Get-ChildItem -LiteralPath $h -Directory -Filter 'sub-*' -ErrorAction SilentlyContinue)) {
            $found += @(Get-ChildItem -LiteralPath $d.FullName -File -Filter 'sub-*-report.md' -ErrorAction SilentlyContinue)
        }
    }
    $recent = @($found | Where-Object { ($now - $_.LastWriteTime).TotalHours -lt 24 -and -not $sessions.ContainsKey(($_.BaseName -replace '-report$', '').ToLowerInvariant()) } | Sort-Object LastWriteTime -Descending | Select-Object -First 5)
    if ($recent.Count) {
        Write-Output ''
        Write-Output "최근 24시간 안에 끝난 보고서 ($projectDir):"
        foreach ($f in $recent) { Write-Output "  $(Format-Span ($now - $f.LastWriteTime).TotalSeconds) 전  $($f.BaseName -replace '-report$', '')  $(Get-FirstLine $f.FullName)" }
    }
}
exit 0
