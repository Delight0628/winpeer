# E500 双机互联

把局域网里的另一台 Windows 主机 **E500** 当作本机（笔记本 **DELIGHT**）的外挂磁盘与外挂算力，实现双向文件访问和远程命令执行。

## 网络拓扑

```
DELIGHT  笔记本  192.168.18.111
     │
     │  SMB   445    读写 E500 的共享盘
     │  WinRM 5985   在 E500 上执行命令（用它的 CPU / 内存）
     ▼
E500     台式机   192.168.18.203
     │
     │  SMB   445    读写本机的 laptop-c / laptop-d
     ▼
```

注意：两台机器处在同一个 **公用网络（Public）** 网段上，所以两边的防火墙都做了 IP 白名单，只放行对方那一个 IP。

## 能力矩阵

| 方向 | 机制 | 用途 |
|---|---|---|
| 笔记本 → E500 磁盘 | SMB 映射 `Z:` | 直接读写 E500 的文件 |
| 笔记本 → E500 算力 | WinRM | 在 E500 上跑 node / python / 构建 |
| E500 → 笔记本磁盘 | SMB `laptop-c` / `laptop-d` | E500 反向读写本机文件 |
| 笔记本 → E500 文件回传 | SMB 共享目录 | 脚本与日志的双向传递 |

## 目录结构

```
e500-link/
├── README.md                    本文件
├── credentials.local.md         账户密码（已被 .gitignore 排除）
├── scripts/
│   ├── setup-laptop-reverse.ps1 本机侧：建 e500 账户、开共享、六项加固
│   ├── harden-e500.ps1          E500 侧：IP 白名单、SMB 加固、锁定策略
│   ├── setup-e500-winrm.ps1     E500 侧：启用 WinRM
│   ├── setup-e500-ssh.ps1       E500 侧：启用 OpenSSH（备用方案）
│   ├── set-trust.ps1            本机侧：设置 WinRM TrustedHosts
│   └── fix-winrm-trust.cmd      上面脚本的自提权启动器
└── logs/                        执行日志
```

## 部署顺序

1. **E500 侧**：以管理员身份运行 `scripts/setup-e500-winrm.ps1`
   （它的实际路径在 E500 上是 `D:\e500-share\setup-remote.ps1`，通过 `Z:` 盘投递）
2. **本机侧**：以管理员身份运行 `scripts/setup-laptop-reverse.ps1`
3. **本机侧**：双击 `scripts/fix-winrm-trust.cmd`，在 UAC 弹窗点「是」
4. **E500 侧**：以管理员身份运行 `scripts/harden-e500.ps1`

## 日常使用

```powershell
# 映射盘符（已持久化，重启后自动恢复）
net use Z: \\192.168.18.203\e500 /user:trae <密码> /persistent:yes

# 在 E500 上执行命令
$c = New-Object System.Management.Automation.PSCredential('trae', (ConvertTo-SecureString '<密码>' -AsPlainText -Force))
Invoke-Command -ComputerName 192.168.18.203 -Credential $c -ScriptBlock { node -v; python --version }
```

## 安全设计

| 措施 | 作用 |
|---|---|
| 防火墙 IP 白名单 | 445 只放行对方 IP，杜绝同网段陌生设备扫描 |
| 关闭系统默认 SMB 入站 | 系统默认规则对所有地址开放，是最大隐患 |
| SMB 签名（客户端+服务端） | 防 ARP 欺骗与中间人 |
| 关闭 SMB1 | 防永恒之蓝一类老漏洞 |
| 关闭不安全来宾登录 | 杜绝无密码访问 |
| 专用账户，不暴露主账户 | 本机用 `e500`，E500 用 `trae` |
| 账户锁定 5 次 / 15 分钟 | 抗密码爆破 |

### 已知短板

- IP 由 DHCP 分配，路由器重新分址后白名单会失效，需要改规则里的 IP。
- `Enable-PSRemoting` 在 E500 上自动设置了 `LocalAccountTokenFilterPolicy`，这是 WinRM 让本地账户获得完整权限的必要条件，但也意味着 `trae` 的密码等同于 E500 的管理员密码。
- E500 的 `OpenSSH` 卡在 `InstallPending` 状态，SSH 通道尚未启用；当前远程执行走 WinRM。

## 待办

- [ ] 把 E500 的 C: / D: / E: 三个盘都开放给本机
- [ ] WinRM 防火墙从「对所有地址」收紧到只允许 192.168.18.111
- [ ] 生成 `e500.ps1` 封装，让远程执行变成一句话
- [ ] 把 `trae` / `e500` 换成随机强密码
- [ ] 评估是否降级 `trae` 的管理员权限
