#!/usr/bin/env bash
# Windows 11 Docker VM + Tailscale access
# GitHub Codespaces target: allow up to 4 hours of inactivity before auto-stop.
# IMPORTANT: Codespaces timeout is controlled by GitHub account/repository settings,
# not by this script. Set it in GitHub: Codespaces settings -> Default idle timeout
# (choose 4 hours if offered). Keep the Codespace active for the intended 3-hour run.
# Run on a Linux host that supports KVM and /dev/net/tun.
set -Eeuo pipefail

if [[ "${EUID}" -ne 0 ]]; then
  echo "Run as root: sudo bash rdp.sh"
  exit 1
fi

echo "== GitHub Codespaces runtime reminder =="
echo "Target: keep this Codespace available for a 3-hour RDP session."
echo "Set Codespaces default idle timeout to 4 hours in GitHub Settings > Codespaces."
echo "This script cannot change GitHub's idle timeout or maximum-lifetime policy."
echo "The Codespace may still stop if GitHub/user policy stops it."
echo
echo "== Checking host capabilities =="
if [[ ! -e /dev/kvm ]]; then
  echo "ERROR: /dev/kvm is missing. This host cannot run this KVM-based Windows VM as configured."
  echo "A script cannot enable KVM if the hosting provider does not expose hardware virtualization."
  exit 1
fi
if [[ ! -e /dev/net/tun ]]; then
  echo "ERROR: /dev/net/tun is missing. Tailscale networking may not work on this host."
  exit 1
fi

echo "== Installing Docker and dependencies =="
apt-get update
apt-get install -y docker.io docker-compose curl ca-certificates
systemctl enable --now docker

echo
read -rsp "Set a Windows password (at least 8 characters): " WINDOWS_PASSWORD
echo
if [[ ${#WINDOWS_PASSWORD} -lt 8 ]]; then
  echo "Password must be at least 8 characters."
  exit 1
fi

echo "== Preparing persistent Windows storage =="
mkdir -p /opt/windows-storage /root/dockercom
cd /root/dockercom

cat > windows.yml <<EOF
version: "3.9"
services:
  windows:
    image: dockurr/windows
    container_name: windows
    environment:
      VERSION: "11"
      USERNAME: "MASTER"
      PASSWORD: "${WINDOWS_PASSWORD}"
      RAM_SIZE: "7G"
      CPU_CORES: "4"
    devices:
      - /dev/kvm
      - /dev/net/tun
    cap_add:
      - NET_ADMIN
    ports:
      - "8006:8006"
      - "3389:3389/tcp"
      - "3389:3389/udp"
    volumes:
      - /opt/windows-storage:/storage
    restart: unless-stopped
EOF
unset WINDOWS_PASSWORD

echo "== Validating and starting Windows container =="
docker-compose -f windows.yml config >/dev/null
docker-compose -f windows.yml up -d

echo "== Installing Tailscale =="
curl -fsSL https://tailscale.com/install.sh | sh

mkdir -p /var/lib/tailscale
if pgrep -x tailscaled >/dev/null; then
  echo "tailscaled is already running."
else
  nohup tailscaled --state=/var/lib/tailscale/tailscaled.state \
    > /var/log/tailscaled.log 2>&1 &
fi

sleep 3
echo
echo "== Finish Tailscale sign-in =="
echo "Run this command and open the sign-in URL it prints:"
echo "  tailscale up"
echo
echo "After signing in, get this machine's Tailscale IP with:"
echo "  tailscale ip -4"
echo
echo "In the official Microsoft Remote Desktop app use:"
echo "  PC name: <Tailscale-IP>"
echo "  Username: MASTER"
echo "  Password: the password you set above"
echo
echo "Windows web console (only reachable from this host unless separately secured):"
echo "  http://127.0.0.1:8006"
echo
echo "Container status: docker ps"
echo "Windows logs: docker logs -f windows"
echo "Persistent Windows disk: /opt/windows-storage"
echo
echo "No 2-3 minute timer is configured in this script."
echo "For a 3-hour target, configure the Codespaces idle timeout to 4 hours in GitHub settings."
echo "The hosting provider can still stop/recycle the machine; this script cannot disable that policy."
