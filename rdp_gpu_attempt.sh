#!/usr/bin/env bash
# Windows 11 Docker VM + Tailscale RDP, with best-effort host GPU device passthrough.
# GPU acceleration requires the host to expose a compatible GPU and virtualization support.
set -Eeuo pipefail

if [[ "$EUID" -ne 0 ]]; then
  echo "Run as root: sudo bash rdp.sh"
  exit 1
fi

 echo "=== Installing Docker and dependencies ==="
apt-get update -y
apt-get install -y docker.io docker-compose curl ca-certificates
systemctl enable --now docker

 echo "=== Checking host GPU devices ==="
GPU_DEVICE_YAML=""
if [[ -d /dev/dri ]]; then
  while IFS= read -r dev; do
    GPU_DEVICE_YAML+="      - ${dev}:${dev}\n"
  done < <(find /dev/dri -maxdepth 1 -type c -print | sort)
  echo "Found /dev/dri graphics devices. Will pass them into the container."
fi
for dev in /dev/nvidia0 /dev/nvidiactl /dev/nvidia-modeset /dev/nvidia-uvm /dev/nvidia-uvm-tools; do
  if [[ -c "$dev" ]]; then
    GPU_DEVICE_YAML+="      - ${dev}:${dev}\n"
  fi
done
if [[ -n "$GPU_DEVICE_YAML" ]]; then
  echo "GPU device nodes found; attempting best-effort passthrough."
else
  echo "No host GPU device nodes found. A script cannot create a physical GPU."
fi

 echo "=== Preparing persistent Windows storage ==="
mkdir -p /root/dockercom /opt/windows-storage
cd /root/dockercom

 echo "=== Setting Windows password ==="
read -rsp "Set Windows password (minimum 8 characters): " WINDOWS_PASSWORD
echo
if [[ ${#WINDOWS_PASSWORD} -lt 8 ]]; then
  echo "Password must be at least 8 characters."
  exit 1
fi

 echo "=== Creating Windows 11 container configuration ==="
cat > windows.yml <<EOF2
version: "3.9"
services:
  windows:
    image: dockurr/windows
    container_name: windows
    environment:
      VERSION: "11"
      USERNAME: "MASTER"
      PASSWORD: "${WINDOWS_PASSWORD}"
      RAM_SIZE: "16G"
      CPU_CORES: "4"
    devices:
      - /dev/kvm
      - /dev/net/tun
$(if [[ -n "$GPU_DEVICE_YAML" ]]; then printf '%b' "$GPU_DEVICE_YAML"; fi)    cap_add:
      - NET_ADMIN
    ports:
      - "8006:8006"
      - "3389:3389/tcp"
      - "3389:3389/udp"
    volumes:
      - /opt/windows-storage:/storage
    restart: unless-stopped
EOF2
unset WINDOWS_PASSWORD

docker-compose -f windows.yml config >/dev/null

echo "=== Starting Windows 11 container ==="
docker-compose -f windows.yml up -d

echo "=== Installing Tailscale ==="
curl -fsSL https://tailscale.com/install.sh | sh
systemctl enable --now tailscaled

echo
echo "=== Sign in to Tailscale ==="
echo "Run: tailscale up"
echo "Then get your Tailscale IP with: tailscale ip -4"
echo
echo "Microsoft Remote Desktop settings:"
echo "  PC name: <Tailscale-IP>:3389"
echo "  Username: MASTER"
echo "  Password: the password you entered above"
echo
echo "Windows disk: /opt/windows-storage (persistent)"
echo "RAM request: 16 GB; CPU request: 4 cores"
if [[ -n "$GPU_DEVICE_YAML" ]]; then
  echo "GPU device passthrough was attempted. Windows GPU acceleration is NOT guaranteed."
else
  echo "No GPU was detected on the host; Windows will not have a dedicated GPU."
fi
echo "Host/provider limits still apply; this script cannot add hardware absent from the host."
echo "Container status: docker ps"
echo "Windows logs: docker logs -f windows"
