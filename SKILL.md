---
name: agent-local-connect
description: 云端 Agent 经 Tailscale 私有组网 + SSH 连接用户本地 Windows 电脑协助开发的全流程：只读摸底、组网、装 sshd（含系统自带 OpenSSH 损坏的替代方案）、写公钥、桌面开关与托盘图标、安全加固询问环节、故障恢复。用户想让 Agent 远程进本地电脑改代码/跑构建/看日志时使用。
---

# Agent Local Connect

让云端 Agent 通过 Tailscale + SSH 进入用户本地 Windows 电脑协助开发。连接方式：**用时才连、连完就断**，非长连接。用户保有桌面开关随时断开，托盘图标显示状态。

## 铁律

1. **加固先询问。** 防火墙收窄、关密码登录、公钥来源绑定等加固步骤，必须先逐项向用户说明挡什么、有什么影响、锁门怎么恢复，用户同意后才执行；同意后分步做、每步验证连接还通。**不得默认自动应用加固。**
2. **不碰用户已有项目。** 本地若有 cloudflared 隧道项目、SSH 连出项目，与入站 sshd 不冲突，全程不要动它们的配置。
3. **改 authorized_keys 用文件直传。** 把内容写成本地文件用 `scp` 覆盖，或用脚本参数传入；禁止在 PowerShell 命令行里拼带引号的内容（如 `from="..."`），转义写坏会把自己锁在门外。
4. **脱敏。** 用户的真实 IP、用户名、主机名、公钥、头像不得写进任何要公开/分享的文件，全部参数化。
5. **只读先行。** 动手前先只读摸底，把现状告诉用户再提方案。

## 用户授权引导协议

以下环节只能由用户本人完成，Agent 不得代替、不得索要凭据。每个环节开始前，Agent 必须先用一句话引导：**接下来会弹出什么、用户点什么、不要给什么、做完告诉我什么**；等用户确认后再继续，并验证结果。

| 环节 | 用户动作 | Agent 引导要点 |
| --- | --- | --- |
| Tailscale 登录 | 本地装客户端并用自己的账号登录 | 密码只输在官方页面/客户端，绝不发给 Agent；建议开 MFA；以托盘已连接为完成信号 |
| 批准 Agent 设备 | 打开 Agent 给的批准链接，核对设备名后批准 | 只批预期的那台设备；批完让用户确认设备列表出现第 2 台，Agent 侧同步验证可见 |
| 管理员 PowerShell | 右键以管理员身份运行，UAC 点「是」（可能输管理员密码/PIN） | 装 sshd / 写公钥 / 加固三步需要；环境检查与装开关不需要。密码只输系统弹窗 |
| 确认公钥 | 把 Agent 公钥存为 `agent.pub` 并运行写入脚本 | 先报公钥指纹让用户核对；只给公钥，私钥永不离开 Agent |
| 首次连接 | 核对主机密钥指纹 | Agent 报指纹，用户与本地 host key 指纹比对一致再继续 |
| 加固同意 | 逐项听说明，同意哪项做哪项，脚本内逐项输 `YES` | 见铁律 1；不同意跳过，不影响基本连接 |
| 日常开关 | 双击桌面开关，UAC 点「是」 | 提前说明这是每次都要点的设计内确认，关掉后 Agent 无法自开 |

不需要用户登录的：下载 Win32-OpenSSH（免登录）、Agent 侧生成密钥/发起组网/连接验证。全程不得向用户索要 Windows 密码、Tailscale 密码或私钥。偶发 SmartScreen/杀毒拦截时，引导用户确认来源为微软官方 GitHub 后再放行；PowerShell 执行策略用单次 `-ExecutionPolicy Bypass`，不改系统设置。

## 全流程

### 1. 只读摸底

让用户在本地 PowerShell 跑 `scripts/Check-Environment.ps1`（或等价只读命令），查清：

- cloudflared 是否在跑（隧道项目，不冲突、勿动）
- 是否装了 Cloudflare WARP 客户端（全局代理，与 Tailscale 可能冲突，需避开）
- Tailscale 是否已装、是否在线、本机 tailnet 地址
- OpenSSH 服务器状态、22 端口是否空闲

### 2. Tailscale 组网

- 用户本地装 Tailscale 并登录；Agent 侧发起加入同一 tailnet，给用户批准链接，用户点批准。
- 确认双方都在 tailnet 内、能看到对方地址。此步不改用户任何现有网络配置。

### 3. 装 sshd

优先系统自带 OpenSSH.Server 可选功能；**但它可能损坏**，识别信号：

- sshd 服务启动 60 秒超时，事件日志为空，前台调试无输出
- `sshd.exe -V` 退出码 `-1073741511`（入口点找不到，目录文件版本混杂）
- 卸载重装可选功能无效；winget 源里没有 `Microsoft.OpenSSH.Beta` 包

出现以上信号直接放弃系统自带版，改从微软官方 GitHub Win32-OpenSSH 下载 zip 装到 `C:\Program Files\OpenSSH`，跑自带 `install-sshd.ps1` 注册服务 + 防火墙放行 22。`scripts/Install-Sshd.ps1` 已封装这条路径（管理员 PowerShell 运行）。提醒用户：独立包不自动更新，出漏洞需手动升级。

验证：`sshd.exe -V` 退出码 0、`Get-Service sshd` 为 Running、设为自动启动。

### 4. 写公钥

Agent 生成/确认自己的 SSH 公钥，让用户跑 `scripts/Add-AgentKey.ps1 -PublicKeyFile .\agent.pub`。要点：

- 两处都写：`~/.ssh/authorized_keys` 和 `C:\ProgramData\ssh\administrators_authorized_keys`（管理员账号走后者）
- 纯 ASCII 编码（PowerShell 5.1 默认编码 sshd 可能不认）
- 收紧 ACL：`administrators_authorized_keys` 只给 Administrators 与 SYSTEM

### 5. Agent 侧连接验证

```bash
ssh -i <私钥路径> -o IdentitiesOnly=yes -o ConnectTimeout=15 <用户名>@<tailnet地址> "hostname; whoami"
```

坑：Agent 执行环境的 `HOME` 可能不是私钥目录，不显式 `-i` 会「主机密钥交换成功但认证被拒」，别误判为本地配置问题。某些云端环境需要经代理出站时，用 `ProxyCommand` 参数化注入（见 `scripts/agent-connect.sh` 的 `AGENT_SSH_PROXY_COMMAND`），不要把环境细节写死进公开文件。

把连接方式固化成一个脚本/别名，以后直接用。本地电脑需开机联网才能连；默认 shell 是 PowerShell/cmd。

### 6. 桌面开关 + 托盘图标

跑 `scripts/Install-RemoteToggle.ps1 -AgentName "<Agent名>"`（可传 `-IconOnPath`/`-IconOffPath` 换成 Agent 头像 .ico，绿点=开、灰=关）：

- 桌面快捷方式：双击切换 sshd 启停，弹 UAC 确认，切换完弹窗告知已开启/已关闭
- 托盘常驻图标：开机自启，三档悬停文案——**已关闭 / 已开启（未运行）/ 运行中**（Agent 用时才连，不要写「未连接」）
- 四种状态变化弹窗：开启、关闭、Agent 开始运行、运行结束
- 双击托盘图标也可切换，右键菜单可退出托盘

说明边界：开关只控制 sshd，不动 Tailscale 与用户其他项目；关掉后 Agent 无法远程自己打开。

### 7. 安全评审与加固（询问环节）

装完后主动做一次评审并如实汇报：默认状态 sshd 监听所有网卡、密码登录开启、防火墙 22 对所有来源放行。公网不暴露（不发布到隧道、不做端口映射），真实缺口是**局域网可达 + 密码登录**。

然后按铁律 1 逐项询问三项加固，用户同意哪项做哪项：

1. 防火墙 22 仅放行 Tailscale 网段 `100.64.0.0/10`（无副作用）
2. `PasswordAuthentication no` + `AllowUsers <用户名>`（公钥丢失只能本地恢复）
3. 公钥绑定 `from="<Agent tailnet 地址>"`——**先从 sshd 日志确认 Agent 真实来源 IP 再写**，用文件直传写入，写完立即验证连接

每步做完验证连接还通，再做下一步。`scripts/Harden-Sshd.ps1` 每一项是独立开关且运行前逐项确认。

残余风险也要说清：Agent 私钥在云端无口令、登录管理员账号 = 完整管理员 shell，开关关掉可归零；Tailscale 默认 ACL 下 tailnet 内设备可达本地端口，建议账号开 MFA。

## 故障恢复

- **锁门**（authorized_keys 写坏/来源绑定错误）：用户本地管理员 PowerShell 重写两处公钥文件（纯 ASCII + ACL）并 `Restart-Service sshd`，命令见 README「坑位清单 · 异常处理」。
- **sshd 起不来**：`sshd.exe -V` 看退出码，非 0 按第 3 步重装 GitHub 版；看 OpenSSH/Operational 事件日志。
- **认证被拒但主机密钥交换成功**：先查 Agent 侧是否显式带了私钥（`-i` + `IdentitiesOnly=yes`），再查本地文件编码与 ACL。
