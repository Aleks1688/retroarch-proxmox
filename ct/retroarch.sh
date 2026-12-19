#!/usr/bin/env bash
# Copyright (c) 2021-2026 community-scripts ORG
# Author: Aleks1688
# License: MIT | https://github.com/community-scripts/ProxmoxVE/raw/main/LICENSE
# Source: https://www.retroarch.com/
#
# RetroArch game console + Sunshine/Moonlight streaming in an LXC.
# iGPU (Intel/AMD) hardware render + VAAPI encode when var_gpu=yes.
# ROMs mounted by the admin via host bind (NAS CIFS or local folder).

APP="RetroArch"
var_tags="${var_tags:-games;media}"
var_cpu="${var_cpu:-4}"
var_ram="${var_ram:-4096}"
var_disk="${var_disk:-32}"
var_os="${var_os:-ubuntu}"
var_version="${var_version:-24.04}"
var_unprivileged="${var_unprivileged:-0}"
var_gpu="${var_gpu:-yes}"

header_info "$APP"
variables
color
catch_errors

function update_script() {
  header_info
  check_container_storage
  check_container_resources
  if [[ ! -d /opt/retroarch ]]; then
    msg_error "No ${APP} Installation Found!"
    exit
  fi
  msg_info "Updating RetroArch (buildbot stable)"
  latest=$(get_latest_github_release "libretro/RetroArch")
  cd /tmp
  fetch_to_tmp "RetroArch.7z" "https://buildbot.libretro.com/stable/${latest}/linux/x86_64/RetroArch.7z"
  7z x RetroArch.7z -y >/dev/null 2>&1
  app=$(find /tmp -name '*.AppImage' | head -1)
  chmod +x "$app" && "$app" --appimage-extract >/dev/null 2>&1
  rm -rf /opt/retroarch && mv /tmp/squashfs-root /opt/retroarch
  chown -R retro:retro /opt/retroarch
  msg_ok "Updated RetroArch"
  msg_info "Restarting services"
  systemctl restart retro-x retro-wm retro-ra retro-sunshine
  msg_ok "Restarted"
  exit
}

start
build_container
description

msg_info "Creating Service User"
useradd -m -u 1000 -G audio,video,input,render retro
loginctl enable-linger retro
mkdir -p /run/user/1000
chown retro:retro /run/user/1000
echo "d /run/user/1000 0700 retro retro -" > /etc/tmpfiles.d/retro-user.conf
echo "L /run/udev/data - - - - /opt/host-udev-data" > /etc/tmpfiles.d/retro-udev.conf
systemd-tmpfiles --create
msg_ok "Created Service User"

msg_info "Installing Dependencies"
$STD apt-get update
$STD apt-get install -y xorg openbox pipewire pipewire-pulse wireplumber \
  imagemagick x11-apps joystick evtest unzip unclutter dbus-x11 curl ca-certificates p7zip-full \
  libretro-snes9x libretro-beetle-pce-fast libretro-gambatte libretro-genesisplusgx libretro-nestopia libretro-mgba libretro-beetle-psx
if [ "${var_gpu:-yes}" = "yes" ]; then
  $STD apt-get install -y intel-media-va-driver vainfo
fi
msg_ok "Installed Dependencies"

msg_info "Installing RetroArch 1.21 (buildbot)"
latest=$(get_latest_github_release "libretro/RetroArch")
cd /tmp
fetch_to_tmp "RetroArch.7z" "https://buildbot.libretro.com/stable/${latest:-1.21.0}/linux/x86_64/RetroArch.7z"
7z x RetroArch.7z -y >/dev/null 2>&1
app=$(find /tmp -name '*.AppImage' | head -1)
chmod +x "$app" && "$app" --appimage-extract >/dev/null 2>&1
mv /tmp/squashfs-root /opt/retroarch
msg_ok "Installed RetroArch"

msg_info "Installing Sunshine"
fetch_to_tmp "sunshine.deb" "$(curl -fsSL https://api.github.com/repos/LizardByte/Sunshine/releases/latest | grep browser_download_url | grep 'ubuntu24.04_amd64.deb' | cut -d'"' -f4 | head -1)"
$STD apt-get install -y /tmp/sunshine.deb
msg_ok "Installed Sunshine"

msg_info "Installing Cores (buildbot stable)"
CD=/home/retro/.config/retroarch/cores
mkdir -p "$CD"
for so in /usr/lib/x86_64-linux-gnu/libretro/*.so; do ln -sf "$so" "$CD/$(basename "$so")"; done
fetch_to_tmp "cores.7z" "https://buildbot.libretro.com/stable/${latest:-1.21.0}/linux/x86_64/RetroArch_cores.7z"
7z x cores.7z -o/tmp/cores -y >/dev/null 2>&1
find /tmp/cores -name '*_libretro.so' -exec cp -f {} "$CD/" \; 2>/dev/null
chown -R retro:retro "$CD"
msg_ok "Installed Cores"

msg_info "Configuring Xorg"
if [ "${var_gpu:-yes}" = "yes" ]; then
cat <<'XEOF' > /etc/X11/xorg-retro.conf
Section "Device"
    Identifier "GPU"
    Driver "modesetting"
    Option "AccelMethod" "glamor"
    Option "DRI" "3"
EndSection
Section "Screen"
    Identifier "Screen0"
    Device "GPU"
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
msg_ok "Configured Xorg"

msg_info "Creating Services"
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
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-wm.service <<SEOF
[Unit]
Description=Retro Openbox
After=retro-x.service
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
Description=RetroArch
After=retro-x.service retro-wm.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=HOME=/home/retro
Environment=SDL_AUDIODRIVER=pipewire
ExecStartPre=/bin/bash -c "for i in \$(seq 20); do XDG_RUNTIME_DIR=/run/user/1000 pactl info >/dev/null 2>&1 && break; sleep 0.5; done; XDG_RUNTIME_DIR=/run/user/1000 pactl list short sinks | grep -q retro_sink || XDG_RUNTIME_DIR=/run/user/1000 pactl load-module module-null-sink sink_name=retro_sink"
ExecStart=/usr/bin/dbus-run-session -- /opt/retroarch/AppRun --menu
Restart=always
[Install]
WantedBy=multi-user.target
SEOF
cat > /etc/systemd/system/retro-sunshine.service <<SEOF
[Unit]
Description=Sunshine stream server
After=retro-x.service
[Service]
User=retro
Environment=DISPLAY=:0
Environment=XDG_RUNTIME_DIR=/run/user/1000
Environment=HOME=/home/retro
ExecStart=/usr/bin/sunshine
LimitNICE=-15
LimitRTPRIO=99
Restart=always
[Install]
WantedBy=multi-user.target
SEOF
systemctl enable -q --now retro-x retro-wm retro-sunshine retro-ra
msg_ok "Created Services"

msg_info "Configuring RetroArch"
CFG=/home/retro/.config/retroarch/retroarch.cfg
touch "$CFG"
for kv in "video_vsync:false" "video_refresh_rate:60.000000" "video_hard_sync:false" "video_frame_delay:0" "video_fullscreen:false" "menu_driver:xmb" "menu_mouse_enable:false" "video_hide_cursor:true" "audio_driver:pulse" "audio_device:retro_sink" "input_joypad_driver:linuxraw" "input_autodetect_enable:true" "input_player1_joypad_index:1" "input_enable_hotkey_btn:10" "input_menu_toggle_btn:12" "input_exit_emulator_btn:11" "config_save_on_exit:true" "libretro_directory:~/.config/retroarch/cores"; do
  k=${kv%%:*}; v=${kv##*:}
  grep -q "^$k = " "$CFG" && sed -i "s|^$k = .*|$k = \"$v\"|" "$CFG" || echo "$k = \"$v\"" >> "$CFG"
done
chown -R retro:retro /home/retro/.config/retroarch
msg_ok "Configured RetroArch"

msg_ok "Completed Successfully!\n"
echo -e "${INFO}${YW}Sunshine Web UI: ${CL}${BGN}https://${IP}:47990${CL}"
echo -e "${TG}1) Open the Web UI, create an admin login${CL}"
echo -e "${TG}2) Moonlight on TV: add ${IP}, 1080p60, 20-30 Mbps, pair PIN${CL}"
echo -e "${TG}3) Gamepad: Settings -> Input -> Port 1 -> Device Index=pad -> Set All Controls -> Save Controller Profile${CL}"
echo -e "${TG}4) ROMs: place files under /roms (host bind) then refresh playlists${CL}"