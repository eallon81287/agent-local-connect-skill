<#
.SYNOPSIS
  远程连接开关 + 托盘状态图标（参数化，可换 Agent 名与图标）。

.DESCRIPTION
  -Toggle  切换 sshd 启停（自动提权弹 UAC），切换完弹窗告知。
  -Tray    托盘常驻：三档状态文案 已关闭 / 已开启（未运行）/ 运行中，
           四种状态变化弹窗（开启、关闭、Agent 开始运行、运行结束），
           双击切换，右键菜单退出。Agent 是用时才连、连完就断，
           所以「已开启（未运行）」是正常状态，不要写成「未连接」。
  图标：把 agent-on.ico / agent-off.ico 放在本脚本同目录即可（绿点=开、灰=关），
        没有则回退系统图标。
#>
param(
    [switch]$Toggle,
    [switch]$Tray,
    [string]$AgentName = 'Agent'
)
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$dir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Get-Icon($name, $fallback) {
    $p = Join-Path $dir $name
    if (Test-Path $p) { New-Object System.Drawing.Icon $p }
    else { [System.Drawing.SystemIcons]::$fallback }
}
$iconOn  = Get-Icon 'agent-on.ico'  'Shield'
$iconOff = Get-Icon 'agent-off.ico' 'Error'

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
function Get-SshdOn { (Get-Service sshd -ErrorAction SilentlyContinue).Status -eq 'Running' }
function Get-Connected {
    try { @(Get-NetTCPConnection -LocalPort 22 -State Established -ErrorAction Stop |
            Where-Object { $_.RemoteAddress -like '100.*' }).Count -gt 0 }
    catch { $false }
}
function Show-Popup($title, $text) {
    $n = New-Object System.Windows.Forms.NotifyIcon
    $n.Icon = $iconOn; $n.Visible = $true
    $n.ShowBalloonTip(4000, $title, $text, [System.Windows.Forms.ToolTipIcon]::Info)
    Start-Sleep -Milliseconds 4500
    $n.Dispose()
}

if ($Toggle) {
    if (-not (Test-Admin)) {
        Start-Process powershell -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$($MyInvocation.MyCommand.Path)`" -Toggle -AgentName `"$AgentName`""
        return
    }
    if (Get-SshdOn) {
        Stop-Service sshd -Force
        Show-Popup "$AgentName 远程已关闭" "sshd 已停止，$AgentName 现在无法连接这台电脑。"
        [System.Windows.Forms.MessageBox]::Show("$AgentName 远程连接已关闭。", "$AgentName 远程开关") | Out-Null
    } else {
        Start-Service sshd
        Show-Popup "$AgentName 远程已开启" "sshd 已启动，$AgentName 可以通过 Tailscale 连接这台电脑。"
        [System.Windows.Forms.MessageBox]::Show("$AgentName 远程连接已开启。", "$AgentName 远程开关") | Out-Null
    }
    return
}

# Tray mode (default)
# Single instance: repeated launches must not spawn duplicate tray icons
$mutex = New-Object System.Threading.Mutex($false, 'AgentRemoteTraySingleInstance')
if (-not $mutex.WaitOne(0)) { return }
$notify = New-Object System.Windows.Forms.NotifyIcon
$notify.Visible = $true
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$itemToggle = $menu.Items.Add("开启/关闭 $AgentName 远程")
$itemExit = $menu.Items.Add('退出托盘图标')
$notify.ContextMenuStrip = $menu
$script:lastOn = $null; $script:lastConn = $null
function Update-State {
    $on = Get-SshdOn; $conn = $on -and (Get-Connected)
    $notify.Icon = if ($on) { $iconOn } else { $iconOff }
    $notify.Text = if ($conn) { "$AgentName 远程运行中" } elseif ($on) { "$AgentName 远程已开启（未运行）" } else { "$AgentName 远程已关闭" }
    if ($null -ne $script:lastOn -and $on -ne $script:lastOn) {
        if ($on) { $notify.ShowBalloonTip(4000, "$AgentName 远程已开启", "sshd 已启动，$AgentName 可以连接这台电脑。", [System.Windows.Forms.ToolTipIcon]::Info) }
        else { $notify.ShowBalloonTip(4000, "$AgentName 远程已关闭", "sshd 已停止，$AgentName 无法连接这台电脑。", [System.Windows.Forms.ToolTipIcon]::Info) }
    }
    if ($null -ne $script:lastConn -and $conn -ne $script:lastConn) {
        if ($conn) { $notify.ShowBalloonTip(4000, "$AgentName 开始运行", "$AgentName 正在这台电脑上执行任务。", [System.Windows.Forms.ToolTipIcon]::Info) }
        else { $notify.ShowBalloonTip(4000, "$AgentName 运行结束", '当前没有正在执行的任务。', [System.Windows.Forms.ToolTipIcon]::Info) }
    }
    $script:lastOn = $on; $script:lastConn = $conn
}
$toggleAction = {
    Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$($MyInvocation.MyCommand.Path)`" -Toggle -AgentName `"$AgentName`""
}
$itemToggle.add_Click($toggleAction)
$notify.add_DoubleClick($toggleAction)
$itemExit.add_Click({ $script:userExit = $true; $notify.Visible = $false; [System.Windows.Forms.Application]::Exit() })
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.add_Tick({ Update-State })
Update-State
$timer.Start()
# Self-healing message loop: Run() returning (exit broadcast, duplicate
# instance teardown) must not kill the tray; only the exit menu item does.
while ($true) {
    try {
        [System.Windows.Forms.Application]::Run()
        if ($script:userExit) { break }
        $notify.Visible = $true
        Start-Sleep -Seconds 2
    } catch {
        Start-Sleep -Seconds 5
    }
}
