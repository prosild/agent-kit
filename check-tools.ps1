# Compares the installed agent tool versions with the versions this kit was last checked against (tool-versions.txt).
# The vendors update their CLIs often; behaviour the kit relies on (modes, hooks, options, model names) can change.
# Usage: powershell -NoProfile -ExecutionPolicy Bypass -File <agent-kit>/check-tools.ps1 [-Accept]
#   prints one line:  TOOLS: OK   or   TOOLS: CHANGED agy 1.5.6 -> 1.5.7; ... (tell the user and continue; re-check only when the user asks)
#   -Accept  records the installed versions as checked (run it after the re-check in RUNBOOK section 14).
# init.ps1 prints this line too, so a change is noticed without anyone having to remember to look.
param([switch]$Accept)

$ErrorActionPreference = 'Continue'
$baseFile  = Join-Path $PSScriptRoot 'tool-versions.txt'
$localFile = if ($env:AGENTKIT_TOOL_VERSIONS_FILE) { $env:AGENTKIT_TOOL_VERSIONS_FILE } else { Join-Path $PSScriptRoot 'tool-versions.local.txt' }
$readFile  = if (Test-Path -LiteralPath $localFile -PathType Leaf) { $localFile } else { $baseFile }
function Get-Ver([string]$exe, [string]$fallback = '') {
    try {
        $cmd = Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $src = if ($cmd -and $cmd.Source) { $cmd.Source } elseif ($fallback -and (Test-Path -LiteralPath $fallback -PathType Leaf -ErrorAction SilentlyContinue)) { $fallback } else { '' }
        if (-not $src) { return 'not-found' }
        $out = (& $src --version 2>$null | Out-String)
        if ($LASTEXITCODE -ne 0) { return 'unknown' }
        if ($out -match '\d+\.\d+\.\d+([-+][0-9A-Za-z.+-]+)?') { return $Matches[0] }
        return 'unknown'
    } catch { return 'unknown' }
}
$agyFallback   = if ($env:LOCALAPPDATA) { [IO.Path]::Combine($env:LOCALAPPDATA, 'agy', 'bin', 'agy.exe') } else { '' }
$codexFallback = if ($env:LOCALAPPDATA) { [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs', 'OpenAI', 'Codex', 'bin', 'codex.exe') } else { '' }
$hcFallback    = if ($env:LOCALAPPDATA) { [IO.Path]::Combine($env:LOCALAPPDATA, 'Programs', 'herdr-core', 'hc.exe') } else { '' }
$now = [ordered]@{
    agy    = Get-Ver 'agy' $agyFallback
    claude = Get-Ver 'claude'
    codex  = Get-Ver 'codex' $codexFallback
    hc     = Get-Ver 'hc' $hcFallback
}
$old = @{}
if (Test-Path -LiteralPath $readFile -PathType Leaf) { foreach ($l in [IO.File]::ReadAllLines($readFile)) { $p = $l.Trim() -split '\s+'; if ($p.Count -ge 2) { $old[$p[0]] = $p[1] } } }
if ($Accept) {
    $rec = [ordered]@{}
    foreach ($k in $now.Keys) {
        $rec[$k] = if ($now[$k] -eq 'unknown' -and $old[$k]) { $old[$k] } else { $now[$k] }
    }
    try { [IO.File]::WriteAllLines($localFile, [string[]]@($rec.Keys | ForEach-Object { "$_ $($rec[$_])" }), [Text.UTF8Encoding]::new($false)) }
    catch { Write-Output "TOOLS: record FAILED ($($_.Exception.Message))"; exit 1 }
    Write-Output ("TOOLS: recorded " + (($rec.Keys | ForEach-Object { "$_ $($rec[$_])" }) -join ', '))
    exit 0
}
# Harness hook configuration integrity check (AgentShield-style check for unresolved <agent-kit>, disabled hooks, or missing guard.mjs).
$homeDir = if ($env:AGENTKIT_HOME) { $env:AGENTKIT_HOME } elseif ($env:USERPROFILE) { $env:USERPROFILE } else { $HOME }
$hookIssues = @()
if ($homeDir) {
    $hookFiles = [ordered]@{
        claude = [IO.Path]::Combine($homeDir, '.claude', 'settings.json')
        codex  = [IO.Path]::Combine($homeDir, '.codex', 'hooks.json')
        agy    = [IO.Path]::Combine($homeDir, '.gemini', 'config', 'hooks.json')
    }
    foreach ($hk in $hookFiles.Keys) {
        $hp = $hookFiles[$hk]
        if (-not (Test-Path -LiteralPath $hp -PathType Leaf -ErrorAction SilentlyContinue)) { continue }
        try {
            $ht = [IO.File]::ReadAllText($hp)
            if ($ht -match '<agent-kit>') { $hookIssues += "$hk hook has unresolved <agent-kit> placeholder ($hp)"; continue }
            $json = $null
            try { $json = $ht | ConvertFrom-Json -ErrorAction Stop }
            catch { $hookIssues += "$hk config is invalid JSON ($hp)"; continue }
            $hasGuardCmd = ($ht -match 'guard\.mjs')
            $hasClaudePlugin = $false
            if ($hk -eq 'claude' -and $json -and $json.PSObject.Properties['enabledPlugins'] -and $json.enabledPlugins) {
                foreach ($ep in $json.enabledPlugins.PSObject.Properties) {
                    if ($ep.Name -match '^agent-kit(@|$)' -and $ep.Value -eq $true) { $hasClaudePlugin = $true; break }
                }
            }
            $disabled = ($json -and $json.PSObject.Properties['disableAllHooks'] -and $json.disableAllHooks -eq $true)
            if ($hk -eq 'agy' -and $json -and $json.PSObject.Properties['agent-kit-guard'] -and $json.'agent-kit-guard') {
                $ag = $json.'agent-kit-guard'
                if ($ag.PSObject.Properties['enabled'] -and $ag.enabled -eq $false) { $disabled = $true }
            }
            if ($disabled) { $hookIssues += "$hk guard.mjs hook is disabled ($hp)" }
            if ($hk -eq 'claude') {
                if ($hasGuardCmd -and $hasClaudePlugin) { $hookIssues += "claude has guard registered in both settings.json and plugin ($hp)" }
                elseif (-not $hasGuardCmd -and -not $hasClaudePlugin) { $hookIssues += "claude config has no guard.mjs hook registered or agent-kit plugin enabled ($hp)" }
            } elseif (-not $hasGuardCmd) {
                $hookIssues += "$hk config has no guard.mjs hook registered ($hp)"
            }
        } catch {}
    }
    # Codex headless review profile (`codex exec -p agentkit-review`): Codex ignores a missing profile file without an
    # error and runs with the user's default permissions, so a missing or outdated copy is reported here.
    $codexHooks = $hookFiles['codex']
    if ((Test-Path -LiteralPath $codexHooks -PathType Leaf -ErrorAction SilentlyContinue) -and ([IO.File]::ReadAllText($codexHooks) -match 'guard\.mjs')) {
        $profSrc = [IO.Path]::Combine($PSScriptRoot, 'tools', 'agentkit-review.config.toml')
        $profDst = [IO.Path]::Combine($homeDir, '.codex', 'agentkit-review.config.toml')
        try {
            $norm = { param($p) ([IO.File]::ReadAllText($p)).TrimStart([char]0xFEFF).Replace("`r`n", "`n") }
            if (-not (Test-Path -LiteralPath $profDst -PathType Leaf -ErrorAction SilentlyContinue)) { $hookIssues += "codex review profile is missing; run install.ps1 -Tools codex ($profDst)" }
            elseif ((& $norm $profDst) -ne (& $norm $profSrc)) { $hookIssues += "codex review profile differs from the kit copy; run install.ps1 -Tools codex ($profDst)" }
        } catch {}
    }
}
$defaultsFile = if ($env:AGENTKIT_DEFAULTS_FILE) { $env:AGENTKIT_DEFAULTS_FILE } elseif (-not $env:AGENTKIT_HOME) { Join-Path $PSScriptRoot 'local-defaults.json' } else { '' }
$defaultIssues = @()
if ($defaultsFile -and (Test-Path -LiteralPath $defaultsFile -PathType Leaf -ErrorAction SilentlyContinue)) {
    try {
        $dt = [IO.File]::ReadAllText($defaultsFile)
        foreach ($m in [regex]::Matches($dt, '\bgemini-4-argon-(?:low|medium|high|xhigh)\b')) {
            if ($defaultIssues -notcontains $m.Value) { $defaultIssues += $m.Value }
        }
    } catch {}
}
$hookSuffix = if ($hookIssues.Count) { " [hooks: WARN $($hookIssues -join '; ')]" } else { '' }
$defaultSuffix = if ($defaultIssues.Count) { " [defaults: WARN retired model ID in local-defaults.json: $($defaultIssues -join ', ')]" } else { '' }
$diff = @($now.Keys | Where-Object {
    # 'unknown' = the tool is there but its version could not be read (e.g. blocked by a sandbox): not a version change.
    if ($now[$_] -eq 'unknown') { $false }
    elseif ($now[$_] -eq 'not-found' -and (-not $old[$_] -or $old[$_] -eq 'not-found' -or $readFile -eq $baseFile)) { $false }
    else { $old[$_] -ne $now[$_] }
} | ForEach-Object { "$_ $(if ($old[$_]) { $old[$_] } else { '?' }) -> $($now[$_])" })
if ($diff.Count) { Write-Output ("TOOLS: CHANGED " + ($diff -join '; ') + " (tell the user and continue; re-check only when the user asks)" + $hookSuffix + $defaultSuffix) }
else { Write-Output ("TOOLS: OK" + $hookSuffix + $defaultSuffix) }
exit 0
