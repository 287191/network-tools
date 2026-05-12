#!/bin/bash
set -e

NETPLAN_DIR="/etc/netplan"
BACKUP_DIR="/home/yw/netplan_backup"
TEMP_FILE="$NETPLAN_DIR/99-temporary-network.yaml"

GREEN='\033[0;32m'
NC='\033[0m'

mkdir -p "$BACKUP_DIR"

list_ifaces() {
    while read -r iface; do
        state=$(cat /sys/class/net/"$iface"/operstate 2>/dev/null || echo unknown)
        if [ "$state" = "up" ]; then
            printf "%b%s (已连接)%b\n" "$GREEN" "$iface" "$NC"
        else
            printf "%s (%s)\n" "$iface" "$state"
        fi
    done < <(ip -o link show | awk -F': ' '{print $2}' | grep -vE '^(lo|bond[0-9]+)$')
}

backup_configs() {
    if [ ! -f "$BACKUP_DIR/.backup_done" ]; then
        sudo cp "$NETPLAN_DIR"/*.yaml "$BACKUP_DIR"/ 2>/dev/null || true
        touch "$BACKUP_DIR/.backup_done"
    fi
}

restore_configs() {
    echo "恢复备份配置..."
    sudo rm -f "$TEMP_FILE"
    if [ -d "$BACKUP_DIR" ] && [ "$(ls -A "$BACKUP_DIR" 2>/dev/null | grep -v '^\.backup_done$')" ]; then
        sudo cp "$BACKUP_DIR"/*.yaml "$NETPLAN_DIR"/ 2>/dev/null || true
        sudo netplan apply
        echo "配置已恢复。"
    else
        echo "没有找到备份文件。"
    fi
    exit 0
}

install_clamav() {
    echo "开始安装 ClamAV..."
    sudo apt update
    sudo apt install -y clamav clamav-daemon
    echo "更新病毒库..."
    sudo systemctl stop clamav-freshclam 2>/dev/null || true
    sudo freshclam || true
    sudo systemctl enable --now clamav-freshclam 2>/dev/null || true
    sudo systemctl enable --now clamav-daemon 2>/dev/null || true
    echo "ClamAV 安装完成。"
    echo "版本信息："
    clamscan --version || true
    exit 0
}

echo "=============================="
echo " 当前系统可用网卡："
echo " 绿色表示网线已连接"
echo "=============================="
list_ifaces
echo

echo "请选择配置方式："
echo "1) DHCP 自动获取 IP"
echo "2) 静态 IP"
echo "3) 恢复备份配置"
echo "4) 网卡聚合 (Bond, 802.3ad/LACP)"
echo "5) 安装 ClamAV 杀毒软件"
echo
read -p "请输入选项 [1-5]: " MODE

case "$MODE" in
    1)
        read -p "请输入要配置的网卡名称: " IFACE
        ;;
    2)
        read -p "请输入要配置的网卡名称: " IFACE
        read -p "请输入 IP 地址（例如 192.168.1.100）: " IPADDR
        read -p "请输入 CIDR 前缀（例如 24）: " CIDR
        read -p "请输入默认网关（例如 192.168.1.1）: " GATEWAY
        read -p "请输入 DNS（多个用逗号分隔，例如 8.8.8.8,1.1.1.1）: " DNS
        ;;
    3)
        restore_configs
        ;;
    4)
        read -p "请输入 Bond 接口名称（默认 bond0）: " BONDNAME
        BONDNAME=${BONDNAME:-bond0}
        read -p "请输入要聚合的网卡名称（多个网卡用空格分隔，例如 eno1 eno2）: " SLAVES
        read -p "Bond 接口使用 DHCP 吗？(y/n): " USE_DHCP
        if [[ ! "$USE_DHCP" =~ ^[Yy]$ ]]; then
            read -p "请输入 Bond IP 地址（例如 192.168.1.100）: " IPADDR
            read -p "请输入 CIDR 前缀（例如 24）: " CIDR
            read -p "请输入默认网关（例如 192.168.1.1）: " GATEWAY
            read -p "请输入 DNS（多个用逗号分隔，例如 8.8.8.8,1.1.1.1）: " DNS
        fi
        ;;
    5)
        install_clamav
        ;;
    *)
        echo "无效选项。"
        exit 1
        ;;
esac

backup_configs
sudo rm -f "$TEMP_FILE"

if [ "$MODE" = "1" ]; then
sudo tee "$TEMP_FILE" >/dev/null <<EOF
network:
  version: 2
  ethernets:
    $IFACE:
      dhcp4: true
EOF
elif [ "$MODE" = "2" ]; then
sudo tee "$TEMP_FILE" >/dev/null <<EOF
network:
  version: 2
  ethernets:
    $IFACE:
      dhcp4: false
      addresses:
        - $IPADDR/$CIDR
      routes:
        - to: default
          via: $GATEWAY
      nameservers:
        addresses: [$DNS]
EOF
elif [ "$MODE" = "4" ]; then
{
echo "network:"
echo "  version: 2"
echo "  ethernets:"
for iface in $SLAVES; do
    echo "    $iface:"
    echo "      dhcp4: false"
done
echo "  bonds:"
echo "    $BONDNAME:"
echo "      interfaces: [$(echo $SLAVES | sed 's/ /, /g')]"
echo "      parameters:"
echo "        mode: 802.3ad"
echo "        mii-monitor-interval: 100"
echo "        lacp-rate: fast"
echo "        transmit-hash-policy: layer3+4"
if [[ "$USE_DHCP" =~ ^[Yy]$ ]]; then
    echo "      dhcp4: true"
else
    echo "      dhcp4: false"
    echo "      addresses:"
    echo "        - $IPADDR/$CIDR"
    echo "      routes:"
    echo "        - to: default"
    echo "          via: $GATEWAY"
    echo "      nameservers:"
    echo "        addresses: [$DNS]"
fi
} | sudo tee "$TEMP_FILE" >/dev/null
fi

echo
echo "配置文件内容："
cat "$TEMP_FILE"
echo
read -p "确认应用该配置？(y/n): " CONFIRM
if [[ ! "$CONFIRM" =~ ^[Yy]$ ]]; then
    echo "已取消。"
    exit 0
fi

sudo netplan apply

echo
echo "当前网络信息："
ip addr
echo
ip route
echo
echo "操作完成。"
