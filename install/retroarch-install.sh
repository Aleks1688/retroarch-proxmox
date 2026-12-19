#!/usr/bin/env bash
# community-scripts install wrapper for RetroArch
# (Standard template — downloads and runs the ct/retroarch.sh installer.)
set -euo pipefail
echo -e "\e[1;35m"
cat <<'EOF'
   ____      _         _  __     ___         _
  |  _ \ ___| |_ _   _| |/ /   / _ \ __ _  | |__  ___
  | |_) / _ \ __| | | | ' /   | | | / _` | | '_ \/ __|
  |  _ <  __/ |_| |_| | . \   | |_| \ (_| | | |_) \__ \
  |_| \_\___|\__|\__,_|_|\_\   \___/ \__,_| |_.__/|___/
EOF
echo -e "\e[0m"
GN=$(echo -e "\e[32m"); RD=$(echo -e "\e[31m"); YW=$(echo -e "\e[33m")
CL=$(echo -e "\e[0m"); BL=$(echo -e "\e[36m"); IP=$(hostname -I | awk '{print $1}')
if [ "$(id -u )" -ne 0 ]; then echo "${RD}Please run as root${CL}"; exit 1; fi
if ! command -v pct >/dev/null 2>&1; then echo "${RD}Not a Proxmox host${CL}"; exit 1; fi
echo "${BL}Retrieving installer...${CL}"
curl -fsSL "https://raw.githubusercontent.com/community-scripts/ProxmoxVE/main/ct/retroarch.sh" -o "/var/tmp/retroarch.tmp"
bash /var/tmp/retroarch.tmp