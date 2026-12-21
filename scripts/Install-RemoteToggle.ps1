<#
.SYNOPSIS
  安装桌面开关快捷方式 + 托盘图标开机自启。

.PARAMETER AgentName
  显示名，如你的 Agent 名字。
.PARAMETER IconOnPath / IconOffPath
  可选：Agent 头像 .ico（绿点=开、灰=关）。不传则用系统图标。
.PARAMETER InstallDir
  安装目录，默认 %USERPROFILE%\AgentRemote。
#>
[CmdletBinding()]
param(
    [string]$AgentName = 'Agent',
    [string]$IconOnPath,
    [string]$IconOffPath,
    [string]$InstallDir = (Join-Path $env:USERPROFILE 'AgentRemote')
)

New-Item -ItemType Directory -Force $InstallDir | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'RemoteToggle.ps1') $InstallDir -Force
if ($IconOnPath)  { Copy-Item $IconOnPath  (Join-Path $InstallDir 'agent-on.ico')  -Force }
if ($IconOffPath) { Copy-Item $IconOffPath (Join-Path $InstallDir 'agent-off.ico') -Force }

$script = Join-Path $InstallDir 'RemoteToggle.ps1'
$shell = New-Object -ComObject WScript.Shell

function New-Shortcut($path, $arguments, $icon) {
    $lnk = $shell.CreateShortcut($path)
    $lnk.TargetPath = 'powershell.exe'
    $lnk.Arguments = $arguments
    $lnk.WorkingDirectory = $InstallDir
    if ($icon -and (Test-Path $icon)) { $lnk.IconLocation = $icon }
    $lnk.Save()
}

$iconOn = Join-Path $InstallDir 'agent-on.ico'
New-Shortcut (Join-Path ([Environment]::GetFolderPath('Desktop')) "$AgentName Remote Toggle.lnk") `
    "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Toggle -AgentName `"$AgentName`"" $iconOn
New-Shortcut (Join-Path ([Environment]::GetFolderPath('Startup')) "$AgentName Remote Tray.lnk") `
    "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Tray -AgentName `"$AgentName`"" $iconOn

Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$script`" -Tray -AgentName `"$AgentName`""
Write-Host "已安装：桌面开关「$AgentName Remote Toggle」+ 托盘图标（开机自启，已启动）。"
Write-Host '开关只控制 sshd，不影响 Tailscale 与其他项目；关掉后 Agent 无法远程自己打开。'
