<#
.SYNOPSIS
  把 Agent 的 SSH 公钥写入 authorized_keys（两处，纯 ASCII + 收紧 ACL）。需管理员 PowerShell。

.PARAMETER PublicKeyFile
  存有 Agent 公钥（一行）的文件路径。推荐用文件传入，避免命令行拼引号转义出错。

.PARAMETER PublicKey
  直接传入公钥字符串（二选一）。

.PARAMETER UserName
  目标 Windows 用户名，默认当前用户。

.NOTES
  本脚本只写纯公钥，不做来源绑定等加固。加固请走 Harden-Sshd.ps1 的逐项询问流程。
#>
[CmdletBinding(DefaultParameterSetName = 'File')]
param(
    [Parameter(Mandatory, ParameterSetName = 'File')][string]$PublicKeyFile,
    [Parameter(Mandatory, ParameterSetName = 'Text')][string]$PublicKey,
    [string]$UserName = $env:USERNAME
)

$admin = (New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
         ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) { throw '需要管理员权限：开始菜单搜 PowerShell -> 右键「以管理员身份运行」-> UAC 弹窗点「是」（可能需输管理员密码/PIN，只输在系统弹窗里），然后重新运行本脚本。' }

if ($PSCmdlet.ParameterSetName -eq 'File') {
    $PublicKey = (Get-Content $PublicKeyFile -Raw).Trim()
}
if ($PublicKey -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-\S+)\s+\S+') {
    throw '公钥格式不正确，应为一行 "ssh-ed25519 AAAA... [注释]"。'
}

$userSshDir = "C:\Users\$UserName\.ssh"
New-Item -ItemType Directory -Force $userSshDir | Out-Null

foreach ($file in @("$userSshDir\authorized_keys", 'C:\ProgramData\ssh\administrators_authorized_keys')) {
    $existing = if (Test-Path $file) { Get-Content $file } else { @() }
    if ($existing -contains $PublicKey) {
        Write-Host "$file 已包含该公钥，跳过。"
    } else {
        # 纯 ASCII 追加：PowerShell 5.1 默认编码写出的文件 sshd 可能不认
        Add-Content -Path $file -Value $PublicKey -Encoding ascii
        Write-Host "已写入 $file"
    }
}

icacls $userSshDir /inheritance:r /grant "${UserName}:(OI)(CI)F" /grant 'SYSTEM:(OI)(CI)F' | Out-Null
icacls 'C:\ProgramData\ssh\administrators_authorized_keys' /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null

Write-Host '公钥写入完成。让 Agent 用 ssh -i <私钥> 连接验证。'
