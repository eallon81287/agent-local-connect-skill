<#
.SYNOPSIS
  SSH 安全加固 —— 逐项询问、逐项确认，绝不默认执行。需管理员 PowerShell。

.DESCRIPTION
  铁律：加固必须先向电脑主人逐项说明影响与锁门恢复方法，得到同意才执行，
  且分步验证连接。本脚本每一项都是独立开关，不带开关就什么都不改；
  即使带了开关，执行前也会打印影响并要求输入 YES 确认。

  -RestrictFirewall   防火墙 22 端口仅放行 Tailscale 网段 100.64.0.0/10
                      （挡局域网设备，无副作用）
  -KeyOnlyAuth        关闭密码登录 + AllowUsers 限定账号
                      （挡密码爆破；公钥丢失只能本地恢复，见 README 坑位清单「异常处理」）
  -BindKeySource      公钥绑定来源 from="<Agent tailnet 地址>"
                      （私钥泄露换来源也用不了；地址写错会锁门，
                        必须先从 sshd 日志确认 Agent 真实来源 IP）

.EXAMPLE
  .\Harden-Sshd.ps1 -RestrictFirewall
  .\Harden-Sshd.ps1 -KeyOnlyAuth -UserName alice
  .\Harden-Sshd.ps1 -BindKeySource -AgentAddress 100.x.y.z -PublicKeyFile .\agent.pub
#>
[CmdletBinding()]
param(
    [switch]$RestrictFirewall,
    [switch]$KeyOnlyAuth,
    [switch]$BindKeySource,
    [string]$UserName = $env:USERNAME,
    [string]$AgentAddress,
    [string]$PublicKeyFile,
    [string]$SshdConfig = 'C:\ProgramData\ssh\sshd_config'
)

if (-not ($RestrictFirewall -or $KeyOnlyAuth -or $BindKeySource)) {
    Write-Host '未指定任何加固项，什么都不做。可用开关：-RestrictFirewall / -KeyOnlyAuth / -BindKeySource'
    Write-Host '请先逐项向电脑主人说明影响并取得同意，再带开关运行。'
    return
}
$admin = (New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
         ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw '需要管理员权限：开始菜单搜 PowerShell -> 右键「以管理员身份运行」-> UAC 弹窗点「是」（可能需输管理员密码/PIN，只输在系统弹窗里），然后重新运行本脚本。' }

function Confirm-Step($title, $impact) {
    Write-Host "`n=== $title ==="
    Write-Host $impact
    $answer = Read-Host '确认执行？输入 YES 继续，其他任意输入跳过'
    return $answer -eq 'YES'
}

if ($RestrictFirewall) {
    if (Confirm-Step '防火墙收窄' '22 端口将仅放行 Tailscale 网段 100.64.0.0/10，局域网设备连不进来。无副作用，随时可改回 Any。') {
        Set-NetFirewallRule -Name sshd -RemoteAddress '100.64.0.0/10'
        Write-Host '已收窄。请让 Agent 立即验证连接还通，再做下一项。'
    }
}

if ($KeyOnlyAuth) {
    if (Confirm-Step '关闭密码登录' "将写入 PasswordAuthentication no 与 AllowUsers $UserName，只认公钥。公钥丢失后只能在本地按 README 坑位清单「异常处理」重写。") {
        $cfg = Get-Content $SshdConfig -Raw
        if ($cfg -notmatch '(?m)^PasswordAuthentication\s+no') { $cfg += "`nPasswordAuthentication no`n" }
        if ($cfg -notmatch "(?m)^AllowUsers\s+$UserName")     { $cfg += "AllowUsers $UserName`n" }
        Set-Content $SshdConfig $cfg -Encoding ascii
        Restart-Service sshd
        Write-Host '已生效。请让 Agent 立即验证公钥连接还通，再做下一项。'
    }
}

if ($BindKeySource) {
    if (-not $AgentAddress -or -not $PublicKeyFile) {
        throw '-BindKeySource 需要 -AgentAddress（先从 sshd 日志确认真实来源 IP）与 -PublicKeyFile。'
    }
    if (Confirm-Step '公钥绑定来源' "公钥将绑定 from=`"$AgentAddress`"，地址写错会把 Agent 锁在门外（本地重写公钥可恢复）。文件将以纯 ASCII 直写，不经命令行拼引号。") {
        $key = (Get-Content $PublicKeyFile -Raw).Trim()
        $line = "from=`"$AgentAddress`" $key"
        foreach ($file in @("C:\Users\$UserName\.ssh\authorized_keys", 'C:\ProgramData\ssh\administrators_authorized_keys')) {
            Set-Content -Path $file -Value $line -Encoding ascii
        }
        icacls 'C:\ProgramData\ssh\administrators_authorized_keys' /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
        Restart-Service sshd
        Write-Host '已绑定。请让 Agent 立即验证连接还通；不通则按 README 坑位清单「异常处理」在本地重写公钥。'
    }
}
