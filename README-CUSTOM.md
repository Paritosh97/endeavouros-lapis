# Custom Enhancements (Fork of `Lenovo-Yoga-Tab-Plus/endeavouros-lapis`)

All changes are staged generically via `lapis-endeavouros-builder/stage-custom-tweaks.sh` and `lapis-endeavouros-builder/custom-overlay/` with **zero personal user data** (no usernames, PIN hashes, tokens, Wi-Fi configs, or IPs).

## What's added for Plasma builds

### Hardware & System
- **Brave hardware video decoding (`iris-vaapi`):** `vpu_drv_video.so`, `99-qcom-iris-dmaheap.rules`, `99-qcom-iris.conf`, `/etc/skel/.config/environment.d/60-iris-vaapi.conf`, and `/etc/skel/.config/brave-flags.conf` (Wayland + ANGLE/GL + VA-API decode).
- **TB520FU top-row hotkey & VT-switch daemon (`tb520fu-hotkeys`):**
  - Key 10 (`372`) → `F13` (`Tools` / Maximize Window)
  - Key 11 (`202`) → `F14` (`Launch (3)` / Split Screen)
  - Key 12 (`203`) → `F15` (`Launch (4)` / Switch or launch Moonlight)
  - Key 14 (`148`) → `chvt 1` (return to Plasma even if frozen)
  - Key 15 (`149`) → `chvt 3` (switch to TTY3 even at SDDM login / lock screen)
- **HiDPI TTY console font:** `FONT=solar24x32` in `/etc/vconsole.conf`.
- **Adreno 750 (`msm`) GPU monitoring for System Monitor (`ksystemstats`):**
  - Custom plugin at `/usr/local/lib/qt6/plugins/ksystemstats/ksystemstats_plugin_gpu.so` (source in `lapis-endeavouros-builder/src/ksystemstats-adreno/`), loaded via `/etc/systemd/user/plasma-ksystemstats.service.d/adreno-gpu.conf`.
  - Reports live GPU usage (`drm-engine-gpu`), memory used/total (`drm-resident-memory` / `drm-total-memory`), core clock (`devfreq/3d00000.gpu/cur_freq`), and temperature (`gpuss*-thermal`).
- **Auto-brightness default:** off by default with the full 15-point Android curve still seeded (re-enable anytime with `lapis-kwin-autobright on` or Display Settings).
- **Auth polish:**
  - SDDM boot screen uses **password only** (no fingerprint button on boot).
  - `sudo` supports **fingerprint** with password fallback (`timeout=10`).

### Desktop, Lock Screen & Apps
- **Numeric PIN Lock Screen + Fingerprint + Password fallback:**
  - Responsive 3×4 touch/mouse + physical keyboard `PinPad.qml` and single-column `MainBlock.qml` (zero overlap in portrait or landscape) with top-center clock patch in `LockScreenUi.qml`.
  - Ships with **no pre-set PIN** — normal password unlock works out of the box. Set a personal lock-screen PIN anytime with:
    ```bash
    sudo lapis-set-pin "$USER"
    ```
- **KWin left/right pair-cycling Split Screen (`lapis-split-screen`)** and **Moonlight focus/launch unit (`lapis-moonlight.service`)**.
- **Moonlight KWin rule (`/etc/skel/.config/kwinrulesrc`):** `Ignore global shortcuts = Force / Yes`.
- **Panel/tray widgets:** compact single-icon Deskflow keyboard toggle (`org.lapis.deskflow-osk`) and Tailscale toggle (`org.lapis.tailscale-toggle`).
- **Additional `extra` packages:** `qbittorrent`, `lmms`, `moonlight-qt`.

## Building
Same as upstream:
```bash
make builder
make plasma
```
