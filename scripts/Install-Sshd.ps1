<#
.SYNOPSIS
  安装 OpenSSH 服务器（sshd）并启动。需管理员 PowerShell。

.DESCRIPTION
  先检测现有 sshd 是否健康；系统自带 OpenSSH.Server 可选功能在部分机器上损坏
  （服务超时、sshd.exe -V 退出码 -1073741511），重装无效、winget 也没有
  Microsoft.OpenSSH.Beta 包。本脚本直接从微软官方 GitHub Win32-OpenSSH
  下载最新版 zip 装到 C:\Program Files\OpenSSH，并注册服务与防火墙规则。
  注意：独立包不自动更新，出漏洞需手动升级（重跑本脚本即可）。
#>
[CmdletBinding()]
param(
    [string]$InstallDir = 'C:\Program Files\OpenSSH'
)

$admin = (New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
         ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw '需要管理员权限：开始菜单搜 PowerShell -> 右键「以管理员身份运行」-> UAC 弹窗点「是」（可能需输管理员密码/PIN，只输在系统弹窗里），然后重新运行本脚本。' }

# 安全护栏：InstallDir 必须位于 Program Files 下，防止误删任意目录
$resolvedParent = [IO.Path]::GetFullPath((Split-Path $InstallDir -Parent))
if ($resolvedParent -ne [IO.Path]::GetFullPath($env:ProgramFiles)) {
    throw "InstallDir 必须直接位于 $env:ProgramFiles 下，当前值：$InstallDir"
}

$exe = Join-Path $InstallDir 'sshd.exe'
if (Test-Path $exe) {
    & $exe -V 2>&1 | Select-Object -First 1
    if ($LASTEXITCODE -eq 0 -and (Get-Service sshd -ErrorAction SilentlyContinue).Status -eq 'Running') {
        Write-Host 'sshd 已健康运行，无需重装。'
        return
    }
}

Write-Host '从微软官方 GitHub 下载 Win32-OpenSSH 最新版...'
$rel = Invoke-RestMethod 'https://api.github.com/repos/PowerShell/Win32-OpenSSH/releases/latest'
$asset = $rel.assets | Where-Object name -eq 'OpenSSH-Win64.zip'
if (-not $asset) { throw '在最新 Release 中未找到 OpenSSH-Win64.zip。' }
$zip = Join-Path $env:TEMP 'OpenSSH-Win64.zip'
Invoke-WebRequest $asset.browser_download_url -OutFile $zip

Stop-Service sshd -Force -ErrorAction SilentlyContinue
Expand-Archive $zip -DestinationPath 'C:\Program Files' -Force
$extracted = 'C:\Program Files\OpenSSH-Win64'
if ((Test-Path $extracted) -and $extracted -ne $InstallDir) {
    if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
    Rename-Item $extracted $InstallDir
}

Write-Host '注册 sshd 服务并放行防火墙 22 端口...'
powershell.exe -ExecutionPolicy Bypass -File (Join-Path $InstallDir 'install-sshd.ps1')
if (-not (Get-NetFirewallRule -Name sshd -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -Name sshd -DisplayName 'OpenSSH Server (sshd)' -Enabled True `
        -Direction Inbound -Protocol TCP -Action Allow -LocalPort 22 | Out-Null
}

Set-Service sshd -StartupType Automatic
Start-Service sshd

& $exe -V 2>&1 | Select-Object -First 1
Write-Host ("sshd 状态: {0}（exit={1}）" -f (Get-Service sshd).Status, $LASTEXITCODE)
Write-Host '下一步：运行 Add-AgentKey.ps1 写入 Agent 公钥。'
