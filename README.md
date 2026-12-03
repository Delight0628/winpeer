# WinPeer

把局域网里一台闲置的 Windows 机器，变成另一台 Windows 的**外挂硬盘**和**外挂算力**。

> Turn an idle Windows PC on your LAN into an extra drive and an extra CPU for your laptop.

优先使用 Windows 原生能力（SMB + WinRM），可选 PsExec 传输以避开本机提权；自带防火墙 IP 白名单、SMB 签名、关闭 SMB1、账户锁定等加固基线。

---

## 为什么不用现成方案

| 需求 | 现成方案 | 取舍 |
|---|---|---|
| 远端目录挂成本地盘 | [sshfs-win](https://github.com/winfsp/sshfs-win)、[rclone](https://github.com/rclone/rclone) | 需要装 WinFsp 驱动或额外二进制；SSH 通道要先装 OpenSSH Server |
| 双向文件同步 | [syncthing](https://github.com/syncthing/syncthing) | 同步 ≠ 直接当盘用，会有副本和冲突 |
| 分布式编译 | [distcc](https://github.com/distcc/distcc)、[nocc](https://github.com/VKCOM/nocc) | 只解决 C/C++ 编译，不解决通用命令 |
| 远程执行库 | [pywinrm](https://github.com/diyan/pywinrm)、[masterzen/winrm](https://github.com/masterzen/winrm) | 是库，不是开箱即用的部署流程 |

WinPeer 填的是这块空白：**Windows 到 Windows、全原生、带加固、四步部署**。适合「家里有一台吃灰的台式机，想拿它的 CPU 和硬盘干活」这种场景。

## 它做了什么

```
本机 LOCAL-PC                                   远端 PEER-PC
192.168.1.10                                    192.168.1.20
      │                                               │
      │  SMB   445   读 / 写远端的 C: D: E:            │
      ├──────────────────────────────────────────────►│
      │                                               │
      │  WinRM 5985  在远端执行命令，用它的 CPU        │
      ├──────────────────────────────────────────────►│
      │                                               │
      │  SMB   445   远端反向读写本机的 C: D:          │
      │◄──────────────────────────────────────────────┤
```

## 快速开始

### 0. 准备

```powershell
git clone <this-repo>
cd winpeer
Copy-Item config.example.ps1 config.ps1
notepad config.ps1          # 填写两台机器的 IP 与账户密码
```

### 1. 远端主机

把整个目录复制到远端，然后**以管理员身份**运行：

```powershell
.\scripts\01-peer.ps1
```

它会启用 WinRM、把配置里列出的磁盘建成共享、建立脚本交换目录，并完成加固。

### 2. 本机

**以管理员身份**运行：

```powershell
.\scripts\02-local.ps1
```

建立反向访问账户、开放本机磁盘、防火墙白名单、加固。

### 3. 信任远端（可选，仅 WinRM 传输需要）

双击 `scripts\03-trust.cmd`，在 UAC 弹窗点「是」。

WinRM 必须在本机以管理员权限设置 `TrustedHosts`。如果本机不方便提权，
可以跳过这一步，直接改用 PsExec 传输：把
[PsExec64.exe](https://live.sysinternals.com/PsExec64.exe) 放到仓库根的
`.tools\` 目录，`peer.ps1` 会自动使用它。PsExec 只走 SMB 445 端口，
**本机不需要任何管理员权限，也不需要 UAC**。

两种传输的取舍：

| 传输 | 本机需提权 | 依赖 | 适用 |
|---|---|---|---|
| PsExec | 否 | `.tools\PsExec64.exe` | 无人值守、远程操作、临时机器 |
| WinRM | 是（仅首次） | Windows 原生 | 长期使用、不想带第三方二进制 |

### 4. 开始用

```powershell
# 映射远端所有磁盘到 Z: Y: X:
.\scripts\peer.ps1 -Map

# 在远端跑命令，用的是它的 CPU 和内存
.\scripts\peer.ps1 -Command "node -v; npm run build"

# 看远端硬件
.\scripts\peer.ps1 -Info
```

## 日常典型用法

**用本机现成的 node_modules 跑远端的项目**——别直接在网络盘上 `npm install`，几百兆小文件走 SMB 会慢到不可用。正确做法是同步后本地跑：

```powershell
robocopy Z:\project D:\work\project /MIR /XD node_modules
cd D:\work\project
npm run build
robocopy D:\work\project Z:\project /MIR /XD node_modules
```

**让远端的服务访问本机的端口**（比如本机跑的数据库）：

```powershell
.\scripts\peer.ps1 -Command "Test-NetConnection 192.168.1.10 -Port 5432"
```

## 安全模型

两台机器默认都在**公用网络**配置下，所以默认拒绝一切入站，再按 IP 白名单开口：

| 措施 | 防的是什么 |
|---|---|
| 防火墙只放行对端单个 IP | 同网段陌生设备扫描与爆破 |
| 关掉系统默认的全地址 SMB 入站规则 | 这是 Windows 共享最大的默认隐患 |
| SMB 签名（客户端 + 服务端） | ARP 欺骗、中间人、重放 |
| 关闭 SMB1 | 永恒之蓝一类历史漏洞 |
| 关闭不安全来宾登录 | 无密码访问 |
| 专用账户，不动你的主账户 | 凭据隔离 |
| 账户锁定 5 次 / 15 分钟 | 密码爆破 |
| `config.ps1` 与日志默认不入库 | 防止凭据随代码泄露 |

### 必须知道的代价

- **`01-peer.ps1` 会开启 `LocalAccountTokenFilterPolicy`**（`Enable-PSRemoting` 自动设置）。这是 WinRM 让本地账户拿到完整管理员令牌的前提，但同时削弱了 UAC 的远程防护。如果你不能接受，请改用非管理员账户 + 显式授权。
- **远端账户等同管理员密码**。请用随机强密码，不要复用你其他地方的密码。
- **IP 白名单依赖固定 IP**。路由器重新分址后规则会失效，需要改 `config.ps1` 里的 IP 并重跑。
- **开放整盘有风险**。`config.example.ps1` 默认只映射 `C:\` `D:\` `E:\`，如果只需要某个目录，把 `PeerShares` 改成具体路径更安全。

## 兼容性

- Windows 10 1809+ / Windows 11，两端都需要 PowerShell 5.1+
- 两台机器需在同一可路由网段，或已建立 VPN
- WinRM 走 HTTP 5985，流量未加密（内容在 SMB 通道里是加密无关的）。跨不可信网络请改用 HTTPS 监听器
- 非 Windows 目标不支持：Linux/macOS 请直接用 SSH + sshfs

## 排错

**`WinRM 无法处理请求 … 0x8009030e`**
没跑第 3 步，或跑在了错误的机器上。`TrustedHosts` 是本机设置，必须在本机执行。

**`System error 5 访问被拒绝`**
本机存了失效的旧凭据。清理后重试：
```powershell
net use \\<peer-ip>\IPC$ /delete
cmdkey /delete:<peer-ip>
```

**`Add-WindowsCapability` 卡在 InstallPending**
Windows Update 通道问题，与 WinPeer 无关。WinRM 已能覆盖远程执行，不需要 OpenSSH。

**共享建好后看不到**
检查远端 `Get-SmbShare`，以及防火墙规则 `WinPeer-SMB-In` 的 `RemoteAddress` 是否是你的本机 IP。

## 许可

MIT
