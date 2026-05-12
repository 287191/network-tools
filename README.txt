network-switch.sh 增强版

新增功能：
5) 安装 ClamAV 杀毒软件
- 自动执行 apt update
- 安装 clamav 和 clamav-daemon
- 更新病毒库
- 启用相关服务

其他功能：
- 网卡状态显示（绿色显示已连接）
- DHCP 自动获取 IP
- 静态 IP 配置
- Bond/LACP 网络聚合
- 自动备份与恢复 Netplan 配置
