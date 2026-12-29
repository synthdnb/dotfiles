# PowerShell 7 (Windows) counterpart of .config/fish/config.fish.
# Dot-sourced by the stub at $PROFILE. No symlinks: they need admin or Developer Mode.
$DotfilesRoot = Split-Path (Split-Path $PSScriptRoot)

### Environment
$env:EDITOR = 'nvim'
$env:LANG = 'en_US.UTF-8' # git messages in English (a git wrapper function would swallow `--`)
$env:CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN = '1'
$env:STARSHIP_CONFIG = Join-Path $DotfilesRoot '.config\starship.toml'
$env:MISE_GLOBAL_CONFIG_FILE = Join-Path $DotfilesRoot '.config\mise\config.toml'

### PATH (first entry wins; missing directories are skipped, as in fish_add_path)
$prepend = @(
    "$env:LOCALAPPDATA\mise\shims", "$HOME\.bin", "$HOME\.local\bin", "$HOME\go\bin",
    "$HOME\.moon\bin", "$HOME\.krew\bin", "$HOME\.nebius\bin"
) | Where-Object { Test-Path -LiteralPath $_ }
$env:Path = @($prepend; $env:Path -split ';' | Where-Object { $_ -and $_ -notin $prepend }) -join ';'
Remove-Variable prepend

### Secrets (same KEY=value file as fish and zsh; never tracked)
if (Test-Path "$HOME\.config\secrets.env") {
    foreach ($line in Get-Content "$HOME\.config\secrets.env") {
        if ($line -match '^\s*([^#=\s][^=]*)=(.*)$') {
            Set-Item "env:$($Matches[1].Trim())" $Matches[2].Trim("'", '"')
        }
    }
}

### Aliases
Set-Alias vim nvim
Set-Alias vi nvim
Set-Alias tf terraform
function mx { moon run @args }
function x { tar --zstd -xvf @args }

# ccb: claude with permissions bypassed, in marshall-mode (see config.fish).
# The skill is only passed where the `ms` plugin is installed.
function ccb {
    $noSkill = '^(-c|--continue|-r|--resume(=.*)?|--from-pr(=.*)?|--teleport(=.*)?|-p|--print)$'
    $plugins = "$HOME\.claude\plugins\installed_plugins.json"
    $skill = -not ($args.Count -and "$($args[0])" -notlike '-*') -and
        -not ($args -match $noSkill) -and
        (Test-Path $plugins) -and (Select-String -Quiet '"ms@' $plugins)
    if ($skill) { claude --permission-mode=bypassPermissions @args '--' /ms:marshall-mode }
    else { claude --permission-mode=bypassPermissions @args }
}

# Antigravity CLI: sessions skip permissions, management subcommands pass through.
function agy {
    $exe = Get-Command agy -CommandType Application -ErrorAction Stop | Select-Object -First 1
    $manage = -split 'acp agent agents changelog conversations help install mcp mic-serve models plugin plugins remote-control update usage -h --help'
    if ($args.Count -and $args[0] -in $manage) { & $exe @args }
    else { & $exe --dangerously-skip-permissions @args }
}

### Functions
function slug([Parameter(Mandatory)][int]$Length) {
    $chars = [char[]](48..57 + 65..90 + 97..122)
    -join (1..$Length | ForEach-Object { $chars[[Security.Cryptography.RandomNumberGenerator]::GetInt32($chars.Count)] })
}
# Local counterpart of .local/bin/rcopy: cmd | rcopy, or rcopy file...
function rcopy { if ($args) { Get-Content $args | Set-Clipboard } else { $input | Set-Clipboard } }

# Helpers from the fish plugin-git
function grt { $top = git rev-parse --show-toplevel; if ($top) { Set-Location $top } }
function gwip { git add -A; git commit -m '--wip--' --no-verify }
function gunwip { if ((git log -n 1 --format=%s) -match '--wip--') { git reset HEAD~1 } }
function gtl { git tag --sort=-v:refname -n -l "$($args[0])*" }
function gignored { git ls-files -v | Select-String -CaseSensitive '^[a-z]' }

### Interactive only
if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected -or -not [Environment]::UserInteractive) { return }
[Console]::OutputEncoding = [Console]::InputEncoding = [Text.UTF8Encoding]::new()

# fish-like line editing: emacs keys, history suggestions, prefix search on up-arrow
Set-PSReadLineOption -EditMode Emacs -HistoryNoDuplicates -BellStyle None
try { Set-PSReadLineOption -PredictionSource History } catch { } # needs a VT terminal
Set-PSReadLineKeyHandler -Key Tab -Function MenuComplete
Set-PSReadLineKeyHandler -Key UpArrow -Function HistorySearchBackward
Set-PSReadLineKeyHandler -Key DownArrow -Function HistorySearchForward

# git abbreviations (git-abbr.txt, from jhillyerd/plugin-git): they expand in place on
# space or enter, only as the first word of a command. Built-in aliases such as gc and
# gp are untouched in scripts and after a pipe.
$GitAbbr = [Collections.Generic.Dictionary[string, string]]::new() # case-sensitive: gbd, gbD
foreach ($line in Get-Content "$PSScriptRoot\git-abbr.txt") {
    $name, $body = $line -split ' ', 2
    if ($body) { $GitAbbr[$name] = $body }
}
function Resolve-GitAbbr([string]$Text) {
    if ($Text -notmatch '(?:^|;|&&|\|\|)\s*(\S+)$' -or -not $GitAbbr.ContainsKey($Matches[1])) { return }
    $name = $Matches[1]
    $body = $GitAbbr[$name]
    if ($body.Contains('{current}')) { $body = $body.Replace('{current}', "$(git branch --show-current 2>$null)") }
    if ($body.Contains('{default}')) {
        $branch = git config --get init.defaultBranch 2>$null
        if (-not $branch -or -not (git branch --list $branch 2>$null)) {
            $branch = if (git branch --list main 2>$null) { 'main' } else { 'master' }
        }
        $body = $body.Replace('{default}', $branch)
    }
    if ($body.Contains('{develop}')) {
        $body = $body.Replace('{develop}', $(if (git branch --list develop 2>$null) { 'develop' } else { 'dev' }))
    }
    [pscustomobject]@{ Start = $Text.Length - $name.Length; Length = $name.Length; Body = $body }
}
function Expand-GitAbbr {
    $line = $null; $cursor = 0
    [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)
    if ($cursor -lt $line.Length -and $line[$cursor] -notmatch '\s') { return }
    $hit = Resolve-GitAbbr $line.Substring(0, $cursor)
    if ($hit) { [Microsoft.PowerShell.PSConsoleReadLine]::Replace($hit.Start, $hit.Length, $hit.Body) }
}
Set-PSReadLineKeyHandler -Key Spacebar -BriefDescription GitAbbrSpace -ScriptBlock {
    Expand-GitAbbr
    [Microsoft.PowerShell.PSConsoleReadLine]::Insert(' ')
}
Set-PSReadLineKeyHandler -Key Enter -BriefDescription GitAbbrEnter -ScriptBlock {
    Expand-GitAbbr
    [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
}

# Ctrl-R history, Ctrl-T files, Alt-C cd
if ((Get-Command fzf -ErrorAction Ignore) -and (Get-Module PSFzf -ListAvailable)) {
    Import-Module PSFzf
    Set-PsFzfOption -PSReadlineChordReverseHistory 'Ctrl+r' -PSReadlineChordProvider 'Ctrl+t' -PSReadlineChordSetLocation 'Alt+c'
}

# starship and zoxide init output, cached per binary path and mtime. The key is part of
# the file name, so a cache file is never rewritten while another shell reads it.
# To force a rebuild: Remove-Item ~/.cache/powershell/init*.ps1
$bins = Get-Command starship, zoxide -CommandType Application -ErrorAction Ignore
$key = ($bins | ForEach-Object { "$($_.Source)@$((Get-Item $_.Source).LastWriteTimeUtc.Ticks)" }) -join ' '
$hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($key))).Substring(0, 12)
$cache = "$HOME\.cache\powershell\init-$hash.ps1"
if (-not (Test-Path $cache)) {
    New-Item -ItemType Directory -Force (Split-Path $cache) | Out-Null
    $own = "$HOME\.cache\powershell\init-$hash.$PID.ps1"
    @(
        "# built from: $key"
        if ($bins.Name -contains 'starship.exe') { starship init powershell --print-full-init }
        if ($bins.Name -contains 'zoxide.exe') { zoxide init powershell } # after starship: it wraps the prompt
    ) | Set-Content $own -Encoding utf8
    . $own
    # Publish it; if another shell was first, drop ours.
    try { [IO.File]::Move($own, $cache) } catch { Remove-Item $own -ErrorAction Ignore }
} else { . $cache }
Remove-Variable bins, key, hash, cache, own, line, name, body -ErrorAction Ignore

# Activate .venv on entering its tree, deactivate on leaving. A venv activated any
# other way is left alone (same rules as __venv_on_pwd in config.fish).
$env:VIRTUAL_ENV_DISABLE_PROMPT = '1'
function Update-AutoVenv {
    if (-not $env:VIRTUAL_ENV) { $env:__venv_auto = $null }
    elseif ($env:VIRTUAL_ENV -ne $env:__venv_auto) { return }
    if ($PWD.Provider.Name -ne 'FileSystem') { return }
    for ($dir = $PWD.ProviderPath; $dir -and $dir -ne $HOME; $dir = Split-Path $dir) {
        if (Test-Path -LiteralPath "$dir\.venv\Scripts\Activate.ps1") {
            if ($env:VIRTUAL_ENV -ne "$dir\.venv") {
                if (Test-Path function:deactivate) { deactivate }
                . "$dir\.venv\Scripts\Activate.ps1"
                $env:__venv_auto = $env:VIRTUAL_ENV
            }
            return
        }
    }
    if ($env:VIRTUAL_ENV -and (Test-Path function:deactivate)) { deactivate; $env:__venv_auto = $null }
}
$ExecutionContext.SessionState.InvokeCommand.LocationChangedAction = { Update-AutoVenv }
Update-AutoVenv
