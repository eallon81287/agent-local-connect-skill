<#
.SYNOPSIS
  只读环境检查：不修改任何配置。摸底 cloudflared / WARP / Tailscale / OpenSSH / 22 端口。
#>
[CmdletBinding()]
param()

Write-Host "== 本机 =="
Write-Host ("主机名: {0}  用户: {1}" -f $env:COMPUTERNAME, $env:USERNAME)

Write-Host "`n== Cloudflare =="
$cf = Get-Service cloudflared -ErrorAction SilentlyContinue
Write-Host ("cloudflared 隧道服务: {0}（在跑也不冲突，勿动）" -f $(if ($cf) { $cf.Status } else { '未安装' }))
$warp = Get-Service 'Cloudflare WARP' -ErrorAction SilentlyContinue
if ($warp) {
    Write-Warning "检测到 Cloudflare WARP 客户端（$($warp.Status)）：它与 Tailscale 都接管网络路由，可能冲突，建议先停用 WARP 再组网。"
} else {
    Write-Host "Cloudflare WARP 客户端: 未安装（好，与 Tailscale 无冲突）"
}

Write-Host "`n== Tailscale =="
$ts = Get-Service Tailscale -ErrorAction SilentlyContinue
Write-Host ("Tailscale 服务: {0}" -f $(if ($ts) { $ts.Status } else { '未安装 -> https://tailscale.com/download/windows' }))
if (Get-Command tailscale -ErrorAction SilentlyContinue) {
    tailscale ip -4 2>$null | ForEach-Object { Write-Host "本机 tailnet 地址: $_" }
}

Write-Host "`n== OpenSSH 服务器 =="
$sshd = Get-Service sshd -ErrorAction SilentlyContinue
Write-Host ("sshd 服务: {0}" -f $(if ($sshd) { "$($sshd.Status) / 启动类型 $($sshd.StartType)" } else { '未安装' }))
foreach ($exe in @("$env:SystemRoot\System32\OpenSSH\sshd.exe", 'C:\Program Files\OpenSSH\sshd.exe')) {
    if (Test-Path $exe) {
        & $exe -V 2>&1 | Select-Object -First 1 | ForEach-Object { Write-Host "$exe -> $_" }
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "$exe 退出码 $LASTEXITCODE：该二进制已损坏（-1073741511 = 入口点找不到），请用 Install-Sshd.ps1 装 GitHub 版替代。"
        }
    }
}

Write-Host "`n== 22 端口 =="
$listen = Get-NetTCPConnection -LocalPort 22 -State Listen -ErrorAction SilentlyContinue
Write-Host $(if ($listen) { "22 端口已被监听（sshd 或其他程序）" } else { "22 端口空闲" })

Write-Host "`n检查完毕（只读，未修改任何东西）。"
