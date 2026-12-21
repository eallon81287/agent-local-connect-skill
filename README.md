<p align="center">
  <img src="assets/banner.svg" alt="Agent Local Connect Skill" width="100%">
</p>

<p align="center">
  <img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue.svg">
  <img alt="Platform: Windows" src="https://img.shields.io/badge/platform-Windows-0078D6.svg">
  <img alt="Network: Tailscale" src="https://img.shields.io/badge/network-Tailscale-242424.svg">
  <img alt="Access: SSH" src="https://img.shields.io/badge/access-SSH-2ea44f.svg">
</p>

# Agent Local Connect Skill

让云端 Personal Agent通过 **Tailscale 私有组网 + SSH** 连接你本地的 Windows 电脑，协助本地项目开发——读代码、改文件、跑构建和测试、看日志、做 git 操作，改动直接落盘在你的电脑上，不用在聊天里来回传文件。

同时给你完整的控制权：桌面一个开关、右下角一个托盘图标，随时手动断开，状态一眼可见。

## 为什么不用远程桌面 / 公网端口

| 方案 | 问题 |
| --- | --- |
| 远程桌面 | Agent 只能看屏幕点鼠标，慢且不可靠；你也无法同时用电脑 |
| 公网暴露 SSH 端口 | 22 端口挂在互联网上被全网扫描爆破 |
| **Tailscale + SSH（本方案）** | 私有加密网络，公网完全看不到；Agent 拿到的是真 shell，干活和本地一样 |

本方案与你电脑上已有的 Cloudflare Tunnel（cloudflared）项目、SSH 连出到服务器的项目互不冲突：隧道是「对外发布」，SSH 连出是「客户端方向」，本方案是「私有网络入站」，三条路各走各的。

## 架构

```mermaid
flowchart LR
    subgraph Cloud["云端"]
        A["云端 Agent<br/>持有 SSH 私钥"]
    end
    subgraph Tailnet["Tailscale 私有网络（加密）"]
        A -. "仅 tailnet 内可达" .-> B
    end
    subgraph Local["你的 Windows 电脑"]
        B["sshd 服务<br/>公钥认证"]
        C["桌面开关<br/>手动启停 sshd"]
        D["托盘图标<br/>已关闭 / 已开启（未运行）/ 运行中"]
        C --> B
        B --> D
    end
    A -- "用时才连 · 连完就断" --> B
```

连接方式是**用时才连、连完就断**，没有常驻会话挂在你的电脑上。开关关掉后，Agent 立刻连不进来，也无法远程自己打开。

## 快速开始

### 方式一：交给 Agent（推荐）

把本仓库的 `SKILL.md` 给你的 Agent，它会按全流程走：只读摸底 → 组网 → 装 sshd → 写公钥 → 生成开关与托盘图标 → 安全加固询问。流程中需要你在本地做的只有：装 Tailscale 并点批准链接、粘贴一两段 PowerShell。

### 方式二：手动脚本

在本地电脑上以**管理员 PowerShell** 依次运行 `scripts/` 下的脚本：

```powershell
# 1. 只读环境检查（不改任何东西）：cloudflared / WARP / Tailscale / OpenSSH / 22 端口状态
powershell -ExecutionPolicy Bypass -File .\scripts\Check-Environment.ps1

# 2. 安装 sshd（自动处理系统自带 OpenSSH 损坏的情况，见下方坑位）
powershell -ExecutionPolicy Bypass -File .\scripts\Install-Sshd.ps1

# 3. 写入 Agent 的公钥（把 Agent 给你的公钥存成文件再传入，避免引号转义问题）
powershell -ExecutionPolicy Bypass -File .\scripts\Add-AgentKey.ps1 -PublicKeyFile .\agent.pub

# 4. 生成桌面开关 + 托盘图标（图标可替换为你自己的 Agent 头像 .ico）
powershell -ExecutionPolicy Bypass -File .\scripts\Install-RemoteToggle.ps1 -AgentName "你的Agent名"
```

前置条件：本地电脑装好 [Tailscale](https://tailscale.com/download/windows) 并登录，批准 Agent 的设备加入同一个 tailnet。

Agent 侧连接（在 Agent 的机器上）：

```bash
AGENT_SSH_USER=<你的Windows用户名> AGENT_SSH_HOST=<你电脑的Tailscale地址> \
  ./scripts/agent-connect.sh "hostname"
```

## 坑位清单（实测踩过）

1. **系统自带 OpenSSH.Server 可能是坏的。** 症状：sshd 服务启动 60 秒超时、事件日志为空、前台调试无输出；`sshd.exe -V` 退出码 `-1073741511`（入口点找不到，目录内文件版本混杂）。卸载重装可选功能无效，winget 源里也没有 `Microsoft.OpenSSH.Beta` 包。**解法**：从微软官方 GitHub [Win32-OpenSSH](https://github.com/PowerShell/Win32-OpenSSH/releases) 下载 zip 装到 `C:\Program Files\OpenSSH`，跑自带 `install-sshd.ps1` 注册服务。`Install-Sshd.ps1` 已自动处理这条路径。注意：独立包不自动更新，出漏洞需手动升级。
2. **authorized_keys 必须纯 ASCII + 收紧 ACL。** PowerShell 5.1 默认编码写出的文件 sshd 可能不认；`.ssh` 目录权限太宽也会被拒。`Add-AgentKey.ps1` 已处理编码与 ACL。管理员账号还要写 `C:\ProgramData\ssh\administrators_authorized_keys`，两处都要写。
3. **改 authorized_keys 不要在命令行拼引号。** `from="..."` 这类带引号的内容经 PowerShell 命令行转义极易写坏，直接把 Agent 锁在门外。**解法**：把文件内容写成本地文件，用 `scp` 直传覆盖，或用脚本的参数传入。
4. **Agent 侧 ssh 要显式指定私钥。** 某些 Agent 执行环境的 `HOME` 不是私钥所在目录，ssh 不会自动带上私钥，表现为「主机密钥交换成功但认证被拒」——看起来像本地配置问题，其实是 Agent 空手敲门。用 `-i <私钥路径> -o IdentitiesOnly=yes`。
5. **WARP 与 Tailscale 可能打架。** Cloudflare WARP 客户端（全局代理）和 Tailscale 都接管网络路由，同时开可能互相干扰；cloudflared 隧道则完全不冲突。`Check-Environment.ps1` 会先查清。
6. **托盘文案要说人话。** Agent 是用时才连的，所以状态是三档：**已关闭 / 已开启（未运行）/ 运行中**，不要写「未连接」——那会让人误以为连接坏了。

## 安全与加固（先询问，再执行）

默认装完的状态：sshd 监听所有网卡、密码登录开启、防火墙 22 端口对所有来源放行。公网层面安全（没做端口映射、没发布到隧道，互联网扫不到），但**局域网内任何设备都能连 22 端口尝试密码爆破**——家里网络还好，公共 WiFi、公司网、被入侵的智能设备都是入口。

三项加固能把攻击面收窄到只剩一条路：

| 加固项 | 挡什么 | 影响 / 风险 |
| --- | --- | --- |
| 防火墙 22 端口仅放行 Tailscale 网段 `100.64.0.0/10` | 局域网设备连不进来 | 无副作用，推荐先做 |
| 关闭密码登录（`PasswordAuthentication no`）+ `AllowUsers` 限定账号 | 密码爆破彻底失效，只认公钥 | 公钥丢失后只能本地恢复（见故障恢复） |
| 公钥绑定来源 `from="<Agent的tailnet地址>"` | 私钥即使泄露，换个来源也用不了 | **写错会把 Agent 锁在门外**；必须先从 sshd 日志确认 Agent 的真实来源地址再写 |

> **铁律：加固步骤必须先逐项询问电脑主人，说明每项挡什么、有什么影响、锁门了怎么恢复，得到同意后才执行；同意后分步做、每步验证连接还通，再做下一步。不得把加固当作默认步骤自动应用。**

`scripts/Harden-Sshd.ps1` 按这个规则设计：每一项是独立开关，运行前逐项打印影响并要求输入确认，不带开关就什么都不改。

残余风险（知情即可）：Agent 的私钥通常在云端、无口令，登录的是你的管理员账号，等于完整管理员 shell——桌面开关关掉可使该风险归零；Tailscale 默认 ACL 下 tailnet 内任何设备可达你电脑端口，账号请开 MFA。

## 故障恢复

**Agent 被锁在门外了**（改 authorized_keys 写坏、来源绑定写错）：在本地管理员 PowerShell 里重写公钥文件即可恢复，不需要重装：

```powershell
# 把 Agent 的公钥重新写入两处（纯 ASCII）
$key = Get-Content .\agent.pub -Raw
Set-Content -Path "$env:USERPROFILE\.ssh\authorized_keys" -Value $key.Trim() -Encoding ascii
Set-Content -Path "C:\ProgramData\ssh\administrators_authorized_keys" -Value $key.Trim() -Encoding ascii
icacls "C:\ProgramData\ssh\administrators_authorized_keys" /inheritance:r /grant "Administrators:F" /grant "SYSTEM:F"
Restart-Service sshd
```

**sshd 起不来**：先跑 `& "C:\Program Files\OpenSSH\sshd.exe" -V; echo exit=$LASTEXITCODE`，非 0 说明二进制损坏，按坑位 1 重装 GitHub 版；再看 `Get-Service sshd` 与事件查看器 OpenSSH/Operational 日志。

**完全卸载**：停服务并删除（`Stop-Service sshd; sc.exe delete sshd`）、删防火墙规则 `sshd`、删桌面开关与托盘自启项、Tailscale 里移除 Agent 设备。

## 仓库结构

```
├── SKILL.md                     # 给 Agent 的全流程与坑位（Agent Skill）
├── skill.yaml                   # Skill 元信息
├── scripts/
│   ├── Check-Environment.ps1    # 只读环境检查
│   ├── Install-Sshd.ps1         # 安装 sshd（处理系统自带损坏）
│   ├── Add-AgentKey.ps1         # 写入 Agent 公钥（ASCII + ACL）
│   ├── Install-RemoteToggle.ps1 # 生成桌面开关 + 托盘图标
│   ├── RemoteToggle.ps1         # 开关/托盘本体（参数化，可换图标）
│   ├── Harden-Sshd.ps1          # 安全加固（逐项确认，绝不默认执行）
│   └── agent-connect.sh         # Agent 侧连接脚本（参数化）
└── assets/banner.svg
```

## License

[MIT](LICENSE)
