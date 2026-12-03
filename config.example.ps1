# ============================================================
#  WinPeer 配置模板
#  复制本文件为 config.ps1 后按实际情况修改。
#  config.ps1 已被 .gitignore 排除，不会进入版本库。
# ============================================================

$Config = @{

    # ---------- 两台机器的身份 ----------
    PeerName  = 'E500'                 # 远端主机名（台式机 / 提供算力的一方）
    PeerIP    = '192.168.18.203'       # 远端主机内网 IP
    LocalName = 'DELIGHT'              # 本机主机名（笔记本 / 发起方）
    LocalIP   = '192.168.18.111'       # 本机内网 IP

    # ---------- 账户 ----------
    PeerUser  = 'trae'                 # 远端远程账户，需在 Administrators 组
    PeerPass  = 'CHANGE-ME-peer'
    LocalUser = 'e500'                 # 本机反向访问账户，标准用户即可
    LocalPass = 'CHANGE-ME-local'

    # ---------- 远端要开放给本机的磁盘 ----------
    # Drive 为映射到本机的盘符，留空表示只建共享不映射
    PeerShares = @(
        @{ Name = 'peer-c'; Path = 'C:\'; Drive = 'Z' }
        @{ Name = 'peer-d'; Path = 'D:\'; Drive = 'Y' }
        @{ Name = 'peer-e'; Path = 'E:\'; Drive = 'X' }
    )

    # ---------- 脚本与日志交换目录（建在远端） ----------
    PeerWorkShare = 'peer-work'
    PeerWorkPath  = 'D:\peer-share'

    # ---------- 本机要反向开放给远端的磁盘 ----------
    LocalShares = @(
        @{ Name = 'local-c'; Path = 'C:\' }
        @{ Name = 'local-d'; Path = 'D:\' }
    )

    # ---------- 其他 ----------
    WinRMPort = 5985
}
