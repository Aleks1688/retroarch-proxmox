#!/usr/bin/env bash
# ============================================================================
#  RetroArch Game Console — Proxmox LXC Installer (interactive)
#  RetroArch + Sunshine/Moonlight streaming, iGPU VAAPI, ROMs from NAS/local.
#  Run as root on a Proxmox node. Style inspired by community-scripts.org.
# ============================================================================
set -o pipefail
APP_ID="retroarch"; APP_NAME="RetroArch Game Console"
echo -e "\e[0;35m"
cat <<'ART'
 ____      _         _  __     ___         _
|  _ \ ___| |_ _   _| |/ /   / _ \ __ _  | |__  ___
| |_) / _ \ __| | | | ' /   | | | / _` | | '_ \/ __|
|  _ <  __/ |_| |_| | . \   | |_| \ (_| | | |_) \__ \
|_| \_\___|\__|\__,_|_|\_\   \___/ \__,_| |_.__/|___/
   RetroArch + Sunshine/Moonlight — Proxmox LXC
ART
echo -e "\e[0m"

msg_ok(){ echo -e "[\e[32m OK \e[0m] $1"; }
msg_info(){ echo -e "[\e[33mINFO\e[0m] $1"; }
msg_err(){ echo -e "[\e[31mFAIL\e[0m] $1"; }

# ---- Prereqs ----
command -v pct >/dev/null 2>&1 || { msg_err "Run on a Proxmox host (pct not found)"; exit 1; }
[ "$(id -u)" -eq 0 ] || { msg_err "Run as root"; exit 1; }

# ---- Interactive prompts ----
DEFAULT_ID=$(( (RANDOM % 900) + 100 ))
while true; do
  CTID=$(whiptail --inputbox "Container ID (100-999999):" 8 60 "$DEFAULT_ID" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
  [[ $CTID =~ ^[1-9][0-9]{2,5}$ ]] && ! pct status "$CTID" >/dev/null 2>&1 && break
  echo "ID занят или некорректен"; sleep 1
done
HOSTNAME=$(whiptail --inputbox "Hostname:" 8 60 "retro" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
DISK=$(whiptail --inputbox "Disk size (GB):" 8 60 "32" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
CORES=$(whiptail --inputbox "CPU cores:" 8 60 "4" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
RAM=$(whiptail --inputbox "RAM (MB):" 8 60 "4096" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1

NETOPT=$(whiptail --title "$APP_NAME" --menu "Network:" 12 60 2 \
  "dhcp" "Получить IP по DHCP (проще)" \
  "static" "Задать статический IP" 3>&1 1>&2 2>&3) || exit 1
if [ "$NETOPT" = "static" ]; then
  IPADDR=$(whiptail --inputbox "IP/CIDR (напр. 10.0.0.100/24):" 8 60 --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
  GW=$(whiptail --inputbox "Gateway:" 8 60 "10.0.0.1" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
  NETCONF="ip=$IPADDR,gw=$GW"
else
  NETCONF="ip=dhcp"
fi

IGPU=$(whiptail --title "$APP_NAME" --yesno "Пробросить iGPU (Intel/AMD)?\nДа = аппаратный рендер+VAAPI-энкод (быстро).\nНет = софт-рендер (Xvfb+llvmpipe, стабильно, медленнее)." 12 60 --defaultno 3>&1 1>&2 2>&3) && GPU=yes || GPU=no

BRIDGE=$(whiptail --inputbox "Bridge:" 8 60 "vmbr0" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1

ROMOPT=$(whiptail --title "$APP_NAME" --menu "ROMs source:" 12 60 2 \
  "nas" "CIFS-шара NAS (host-bind)" \
  "local" "Локальная папка на ноде" 3>&1 1>&2 2>&3) || exit 1
if [ "$ROMOPT" = "nas" ]; then
  ROMSRC=$(whiptail --inputbox "NAS CIFS путь (//IP/share/dir):" 8 70 "//192.168.1.50/media/roms" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
  NASUSER=$(whiptail --inputbox "NAS username:" 8 60 --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
  NASPASS=$(whiptail --passwordbox "NAS password:" 8 60 --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
else
  ROMSRC=$(whiptail --inputbox "Локальная папка с ромами (на ноде):" 8 70 "/var/lib/vz/roms" --title "$APP_NAME" 3>&1 1>&2 2>&3) || exit 1
fi

STORAGE=$(whiptail --title "$APP_NAME" --menu "Storage:" 12 60 3 \
  "local-lvm" "LVM-thin" "local-zfs" "ZFS" "local" "Directory" 3>&1 1>&2 2>&3) || exit 1

# ---- Confirm ----
whiptail --yesno "Создать CT$CTID ($HOSTNAME): ${CORES} CPU, ${RAM}MB, ${DISK}GB, net=$NETOPT, iGPU=$GPU, roms=$ROMOPT?" 12 70 || exit 1

# ---- Template ----
msg_info "Готовлю шаблон Ubuntu 24.04..."
TMPL=$(ls /var/lib/vz/template/cache/ubuntu-24.04*standard*amd64.tar.* 2>/dev/null | head -1)
if [ -z "$TMPL" ]; then
  pveam update >/dev/null 2>&1
  pveam download local ubuntu-24.04-standard_24.04-2_amd64.tar.zst >/dev/null 2>&1
  TMPL=$(ls /var/lib/vz/template/cache/ubuntu-24.04*amd64.tar.* 2>/dev/null | head -1)
fi
[ -n "$TMPL" ] || { msg_err "Не нашёл шаблон ubuntu-24.04"; exit 1; }

# ---- ROMs host mount ----
HOSTROMS=/mnt/retro-roms-$CTID
if [ "$ROMOPT" = "nas" ]; then
  mkdir -p "$HOSTROMS"
  cat > /etc/retro-roms-$CTID.cred <<CRED
username=$NASUSER
password=$NASPASS
CRED
  chmod 600 /etc/retro-roms-$CTID.cred
  grep -q "retro-roms-$CTID" /etc/fstab || echo "$ROMSRC $HOSTROMS cifs vers=3.1.1,iocharset=utf8,credentials=/etc/retro-roms-$CTID.cred,uid=1000,gid=1000,forceuid,forcegid,file_mode=0777,dir_mode=0777,_netdev,nofail,hard 0 0" >> /etc/fstab
  mount "$HOSTROMS" 2>/dev/null && msg_ok "NAS ромы смонтированы" || msg_info "NAS mount отложен (_netdev)"
else
  HOSTROMS="$ROMSRC"
fi

# ---- udev rule (gamepad perms) ----
cat > /etc/udev/rules.d/99-retro-$CTID.rules <<'EOF'
SUBSYSTEM=="input", ATTRS{name}=="Sunshine*", MODE="0666", ENV{ID_INPUT_JOYSTICK}="1"
SUBSYSTEM=="input", ATTRS{name}=="libvirtualhid*", MODE="0666"
EOF
udevadm control --reload-rules 2>/dev/null

# ---- Create CT ----
msg_info "Создаю контейнер CT$CTID..."
pct create "$CTID" "$TMPL" --hostname "$HOSTNAME" --cores "$CORES" --memory "$RAM" --swap 1024 \
  --rootfs "$STORAGE:$DISK" --net0 "name=eth0,bridge=$BRIDGE,$NETCONF" \
  --onboot 1 --unprivileged 0 --features nesting=1 >/dev/null 2>&1 || { msg_err "pct create failed"; exit 1; }

{
  echo "lxc.mount.entry: /run/udev/data opt/host-udev-data none bind,create=dir"
  echo "lxc.apparmor.profile: unconfined"
  echo "lxc.mount.entry: $HOSTROMS roms none bind,create=dir"
  if [ "$GPU" = "yes" ]; then
    echo "lxc.cgroup2.devices.allow: c 226:* rwm"
    echo "lxc.mount.entry: /dev/dri dev/dri none bind,optional,create=dir"
    echo "lxc.cgroup2.devices.allow: c 10:223 rwm"
    echo "lxc.mount.entry: /dev/uinput dev/uinput none bind,optional,create=file"
    echo "lxc.cgroup2.devices.allow: c 10:239 rwm"
    echo "lxc.mount.entry: /dev/uhid dev/uhid none bind,optional,create=file"
  fi
  echo "lxc.cgroup2.devices.allow: c 13:* rwm"
  echo "lxc.mount.entry: /dev/input dev/input none bind,optional,create=dir"
} >> /etc/pve/lxc/$CTID.conf

pct start "$CTID" >/dev/null 2>&1; sleep 15
msg_ok "CT$CTID создан и запущен"

# ---- Inner install ----
msg_info "Устанавливаю RetroArch + Sunshine + ядра (5-10 мин)..."
pct exec "$CTID" -- bash -c "echo 'L /run/udev/data - - - - /opt/host-udev-data' > /etc/tmpfiles.d/retro-udev.conf; systemd-tmpfiles --create; echo 'd /run/user/1000 0700 retro retro -' > /etc/tmpfiles.d/retro-user.conf"
cat > /tmp/retro-inner-$CTID.sh <<'INNER'
#!/bin/bash
set -e
GPU="__GPU__"
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get install -y -qq xorg openbox pipewire pipewire-pulse wireplumber \
  imagemagick x11-apps joystick evtest unzip unclutter dbus-x11 curl ca-certificates p7zip-full \
  libretro-snes9x libretro-beetle-pce-fast libretro-gambatte libretro-genesisplusgx libretro-nestopia libretro-mgba libretro-beetle-psx
if [ "$GPU" = "yes" ] && [ -e /dev/dri/renderD128 ]; then
  DRV=$(readlink -f /sys/class/drm/card0/device/driver 2>/dev/null || echo "")
  case "$DRV" in
    *amdgpu*|*radeon*) DEBIAN_FRONTEND=noninteractive apt-get install -y -qq mesa-va-drivers vainfo ;;
    *) DEBIAN_FRONTEND=noninteractive apt-get install -y -qq intel-media-va-driver vainfo ;;
  esac
fi
id retro >/dev/null 2>&1 || useradd -m -u 1000 -G audio,video,input,render retro
RUID=1000
loginctl enable-linger retro; mkdir -p /run/user/$RUID /home/retro/.config/sunshine /home/retro/.config/retroarch; chown -R retro:retro /run/user/$RUID /home/retro/.config; systemd-tmpfiles --create

# RetroArch 1.21 (buildbot)
mkdir -p /opt; cd /tmp
curl -sL -o RA.7z https://buildbot.libretro.com/stable/1.21.0/linux/x86_64/RetroArch.7z
7z x RA.7z -y >/dev/null 2>&1
APP=$(find /tmp -name '*.AppImage' | head -1); chmod +x "$APP"; "$APP" --appimage-extract >/dev/null 2>&1
rm -rf /opt/retroarch; mv /tmp/squashfs-root /opt/retroarch

# Sunshine
SURL=$(curl -s https://api.github.com/repos/LizardByte/Sunshine/releases/latest | grep browser_download_url | grep 'ubuntu24.04_amd64.deb' | cut -d'"' -f4 | head -1)
curl -sL -o /tmp/sunshine.deb "$SURL"; apt-get install -y -qq /tmp/sunshine.deb

# Cores (stable 1.21 bundle)
CD=/home/retro/.config/retroarch/cores; mkdir -p "$CD"
for so in /usr/lib/x86_64-linux-gnu/libretro/*.so; do ln -sf "$so" "$CD/$(basename "$so")"; done
curl -sL -o /tmp/cores.7z https://buildbot.libretro.com/stable/1.21.0/linux/x86_64/RetroArch_cores.7z
7z x /tmp/cores.7z -o/tmp/cores -y >/dev/null 2>&1
find /tmp/cores -name '*_libretro.so' -exec cp -f {} "$CD/" \; 2>/dev/null
chown -R retro:retro "$CD"

# Xorg config
if [ "$GPU" = "yes" ]; then
cat > /etc/X11/xorg-retro.conf <<XEOF
Section "Device"
    Identifier "IntelGPU"
    Driver "modesetting"
    Option "AccelMethod" "glamor"
    Option "DRI" "3"
EndSection
Section "Screen"
    Identifier "Screen0"
    Device "IntelGPU"
    DefaultDepth 24
    SubSection "Display"
        Depth 24
        Virtual 1920 1080
    EndSubSection
EndSection
Section "ServerFlags"
    Option "BlankTime" "0"
    Option "OffTime" "0"
EndSection
XEOF
XSTART="/usr/bin/Xorg :0 -config /etc/X11/xorg-retro.conf -noreset"
else
XSTART="/usr/bin/Xvfb :0 -screen 0 1920x1080x24"
fi

# Services
cat > /etc/systemd/system/retro-x.service <<SEOF
[Unit]
Description=Retro Xorg
After=network.target
[Service]
Environment=DISPLAY=:0
ExecStart=$XSTART
ExecStartPost=-/bin/sh -c "for i in \$(seq 30); do DISPLAY=:0 xhost +local: >/dev/null 2>&1 && exit 0; sleep 0.5; done; exit 0"
ExecStartPost=-/bin/sh -c "DISPLAY=:0 xset s off -dpms; DISPLAY=:0 xset s noblank"
Restart=always
RestartSec=2
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-wm.service <<SEOF
[Unit]
Description=Openbox WM for retro
After=retro-x.service
Wants=retro-x.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=HOME=/home/retro
ExecStart=/usr/bin/openbox
ExecStartPost=-/bin/sh -c "DISPLAY=:0 unclutter -idle 0 -root >/dev/null 2>&1 &"
Restart=on-failure
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-ra.service <<SEOF
[Unit]
Description=RetroArch persistent
After=retro-x.service retro-wm.service
Wants=retro-x.service retro-wm.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=HOME=/home/retro
Environment=SDL_AUDIODRIVER=pipewire
ExecStartPre=/bin/bash -c "for i in \$(seq 20); do XDG_RUNTIME_DIR=/run/user/1000 pactl info >/dev/null 2>&1 && break; sleep 0.5; done; XDG_RUNTIME_DIR=/run/user/1000 pactl list short sinks | grep -q retro_sink || XDG_RUNTIME_DIR=/run/user/1000 pactl load-module module-null-sink sink_name=retro_sink"
ExecStart=/usr/bin/dbus-run-session -- /opt/retroarch/AppRun --menu
Restart=always
RestartSec=3
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-sunshine.service <<SEOF
[Unit]
Description=Sunshine stream server
After=retro-x.service network.target
Wants=retro-x.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=HOME=/home/retro
ExecStart=/usr/bin/sunshine
LimitNICE=-15
LimitRTPRIO=99
Restart=always
RestartSec=2
[Install]
WantedBy=multi-user.target
SEOF

# RetroArch config (ключевые настройки)
CFG=/home/retro/.config/retroarch/retroarch.cfg; mkdir -p $(dirname "$CFG"); touch "$CFG"
for kv in "video_vsync:false" "video_refresh_rate:60.000000" "video_hard_sync:false" "video_frame_delay:0" "video_fullscreen:false" "menu_driver:xmb" "menu_mouse_enable:false" "video_hide_cursor:true" "audio_driver:pulse" "audio_device:retro_sink" "input_joypad_driver:linuxraw" "input_autodetect_enable:true" "input_player1_joypad_index:1" "input_enable_hotkey_btn:10" "input_menu_toggle_btn:12" "input_exit_emulator_btn:11" "config_save_on_exit:true" "libretro_directory:~/.config/retroarch/cores"; do
  k=${kv%%:*}; v=${kv##*:}
  grep -q "^$k = " "$CFG" && sed -i "s|^$k = .*|$k = \"$v\"|" "$CFG" || echo "$k = \"$v\"" >> "$CFG"
done
chown -R retro:retro /home/retro/.config

systemctl daemon-reload
systemctl enable retro-x retro-wm retro-ra retro-sunshine
systemctl start retro-x; sleep 4; systemctl start retro-wm; systemctl start retro-sunshine; systemctl start retro-ra
INNER
sed -i "s/__GPU__/$GPU/" /tmp/retro-inner-$CTID.sh
pct push "$CTID" /tmp/retro-inner-$CTID.sh /tmp/retro-inner.sh
pct exec "$CTID" -- bash /tmp/retro-inner.sh

IPSHOW=$([ "$NETOPT" = "static" ] && echo "$IPADDR" || echo "$(pct exec $CTID -- hostname -I 2>/dev/null | awk '{print $1}')")
msg_ok "Готово!"
echo -e "\e[0;32m"
cat <<DONE
============================================================
  $APP_NAME установлен: CT$CTID ($HOSTNAME)
  Sunshine Web:  https://${IPSHOW:-<IP>}:47990
  1) Открой Web UI, создай логин/пароль админа
  2) Moonlight на ТВ: добавь ${IPSHOW:-<IP>} → PIN → введи на вкладке PIN
  3) Геймпад к клиенту (ТВ/планшет), 1080p60, 20-30 Mbps
  Настройка кнопок: Settings→Input→Port1→Device Index=пад→Set All Controls→Save Controller Profile
  Хоткеи: Select+Home=меню, Select+Start=выход
============================================================
DONE
echo -e "\e[0m"