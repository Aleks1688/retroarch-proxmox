# RetroArch Game Console — Proxmox LXC Installer

Turn a Proxmox LXC into a full retro gaming console: **RetroArch + Sunshine/Moonlight** streaming to your TV or tablet, with **iGPU hardware acceleration** (Intel/AMD VAAPI) and libretro cores for NES, SNES, Mega Drive, Game Boy, PlayStation, N64, PSP and more.

Gamepad works through Moonlight's virtual Xbox controller — no dongle on the server needed.

## Features

- 🎮 RetroArch 1.21 (buildbot) — XMB menu, smooth (vsync off for headless)
- 📡 Sunshine → Moonlight streaming to TV/tablet (1080p60, hardware VAAPI encode)
- 🕹️ Gamepad via Moonlight virtual Xbox controller (linuxraw + autoconfig)
- 🔊 Audio through a persistent `retro_sink` (RetroArch → Sunshine capture)
- 🖥️ iGPU passthrough (optional): `modesetting` + glamor + VAAPI; software fallback (Xvfb + llvmpipe) if no GPU
- 💾 ROMs via host bind mount: NAS CIFS or local folder
- 🧰 Interactive installer (whiptail): pick VMID, IP, iGPU on/off, disk, ROM source

## Quick install (Proxmox host, as root)

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Aleks1688/retroarch-proxmox/main/retroarch-install.sh)
```

The installer asks for: container ID, hostname, network (DHCP/static), disk, CPU/RAM, **iGPU passthrough yes/no**, ROMs source (NAS CIFS or local), storage.

## After install

1. Open **Sunshine Web UI** `https://<container-ip>:47990` → create admin login.
2. On your TV/tablet, install **Moonlight**, add the container IP, pair with PIN.
3. Moonlight settings: **1080p60, 20–30 Mbps**.
4. Connect your gamepad to the TV/tablet (Moonlight forwards it).
5. Bind buttons: **Settings → Input → Port 1 Controls → Device Index = pad → Set All Controls → Save Controller Profile**.
6. Hotkeys: **Select + Home** = menu, **Select + Start** = quit.
7. ROMs: place files under `/roms` (host bind), then generate/refresh playlists.

## Files

| File | Purpose |
|---|---|
| `retroarch-install.sh` | Standalone interactive installer (host) |
| `ct/retroarch.sh` | community-scripts format installer |
| `install/retroarch-install.sh` | community-scripts host wrapper |
| `frontend-retroarch.json` | entry for community-scripts `frontend.json` |

## Notes / gotchas (learned the hard way)

- **RetroArch version matters:** apt's RetroArch (1.18) is too old for modern buildbot cores (`UNSUPPORTED` → black screen). This installer uses buildbot **RetroArch 1.21** so all cores work.
- **Headless display:** use Xorg `modesetting`+glamor (real GPU) or Xvfb; **disable `video_vsync`** or the menu animations stutter on a headless virtual display.
- **Exclusive fullscreen** on a headless display gives a black screen — use windowed + a window manager (Openbox) maximizing the window.
- **Audio** needs `wireplumber` (session manager) for a default sink; a persistent null-sink (`retro_sink`) decouples RetroArch output from Sunshine capture.
- **Gamepad** is enumerated as Port 2 because Sunshine also creates a virtual mouse (Port 1). Use **Device Index** to point Port 1 at the pad.
- **`config_save_on_exit`**: edit `retroarch.cfg` only while RetroArch is stopped, or the running instance overwrites your edits.

## Status

Prototype verified on a home Proxmox (Intel N100): NES/SNES/Mega Drive/GBA/PlayStation/N64/PSP all running, ~45% CPU under load, ~2% idle, hardware VAAPI encode confirmed.

## License

MIT