#!/bin/bash
set -e

if [ "$EUID" -ne 0 ]; then
    echo "Please run this script as root."
    exit 1
fi

echo "===== VM Starter Script ====="

# 1️⃣ Remove any CD-ROM / ROM sources
echo "Removing CD-ROM and 'ROM' sources from APT..."
sed -i '/^deb cdrom:/d' /etc/apt/sources.list
grep -rl 'ROM' /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null | while read file; do
    echo "Cleaning $file"
    sed -i '/ROM/d' "$file"
done

# 2️⃣ Update & upgrade
echo "Updating package lists and upgrading packages..."
apt update && apt -y upgrade

# 3️⃣ Set static IP interactively
IFACE=$(ip route | grep '^default' | awk '{print $5}')
echo "Detected network interface: $IFACE"

read -p "Enter the static IP with CIDR (e.g., 192.168.50.200/24) [default 192.168.50.200/24]: " STATIC_IP
STATIC_IP=${STATIC_IP:-192.168.50.200/24}

read -p "Enter your gateway IP (e.g., 192.168.50.1) [default 192.168.50.1]: " GATEWAY
GATEWAY=${GATEWAY:-192.168.50.1}

read -p "Enter DNS servers separated by space (e.g., 8.8.8.8 1.1.1.1) [default 8.8.8.8]: " DNS_SERVERS
DNS_SERVERS=${DNS_SERVERS:-8.8.8.8}

echo "Backing up current network config..."
cp /etc/network/interfaces /etc/network/interfaces.bak 2>/dev/null || true

echo "Configuring static IP..."
tee /etc/network/interfaces > /dev/null <<EOF
auto lo
iface lo inet loopback

auto $IFACE
iface $IFACE inet static
    address $STATIC_IP
    gateway $GATEWAY
    dns-nameservers $DNS_SERVERS
EOF

# Explicitly set DNS in resolv.conf so curl/ping works immediately
echo "nameserver ${DNS_SERVERS%% *}" > /etc/resolv.conf
if [[ "$DNS_SERVERS" =~ " " ]]; then
  for ns in $DNS_SERVERS; do
    echo "nameserver $ns" >> /etc/resolv.conf
  done
fi

echo "Restarting networking..."
systemctl restart networking || (ifdown $IFACE && ifup $IFACE)
echo "Static IP set to $STATIC_IP on $IFACE with DNS $DNS_SERVERS"

# 4️⃣ Install essentials
echo "Installing essentials: nano, curl, speedtest-cli, openssh-server..."
apt install -y nano curl speedtest-cli openssh-server

# 5️⃣ Enable SSH
echo "Enabling SSH server..."
systemctl enable ssh
systemctl start ssh

# 6️⃣ Optional Docker installation
read -p "Do you want to install Docker? (y/n): " install_docker
if [[ "$install_docker" =~ ^[Yy]$ ]]; then
    echo "Installing Docker..."
    apt install -y ca-certificates curl gnupg lsb-release

    mkdir -p /etc/apt/keyrings
    curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
    echo \
      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/debian \
      $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

    apt update
    apt install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin

    echo "Adding current user to docker group..."
    usermod -aG docker "$SUDO_USER"
    echo "Docker installed. Log out and back in for group changes."
fi

echo "===== VM Setup Complete! ====="
