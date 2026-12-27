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
- **Shutdown hang safeguards:**
  - `DefaultTimeoutStopSec=15s` in `/etc/systemd/system.conf.d/10-shutdown-timeout.conf` and `/etc/systemd/user.conf.d/10-shutdown-timeout.conf`.
  - `JobTimeoutSec=45s` with `poweroff-force` / `reboot-force` in `/etc/systemd/system/{poweroff,reboot}.target.d/10-force-timeout.conf`.
- **SDDM idle auto-poweroff on battery (`lapis-sddm-idle`):** automatically powers off after 5 minutes if sitting at the login screen on battery (`Discharging`) with no active user session (enabled via `lapis-sddm-idle.service`).
- **Offline Hexagon HTP v75 NPU live-streaming Speech-to-Text (`lapis-npu-stt`):**
  - Strictly NPU-only (`--provider=qnn`, zero CPU fallback), loads on demand when dictation starts (`0 MiB` RAM / `0 W` idle), buffers microphone audio immediately while loading so early words are never lost, and streams live partial updates via `/dev/uinput`.
  - Includes udev rule `70-qcom-fastrpc-cdsp.rules`, panel widget `org.lapis.npu-stt`, and sources under `lapis-endeavouros-builder/src/npu-stt/` (`fastrpc_shim.c` + `lapis_npu_stream.cc`).
  - *Note:* QAIRT runtime libraries and quantized model binaries (`sherpa-onnx-qnn-SM8650-binary-nemotron-3.5-asr-streaming-0.6b-320ms`) are not committed to git; place them under `~/.local/opt/qairt/` and `~/.local/share/lapis-npu-stt/models/` (with `/usr/lib/dsp/cdsp/` symlinks to the device's `fastrpc_shell_unsigned_3` and QAIRT v75 skels).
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
- **Panel/tray widgets:** compact single-icon Deskflow keyboard toggle (`org.lapis.deskflow-osk`), Tailscale toggle (`org.lapis.tailscale-toggle`), On-Screen Keyboard toggle (`org.lapis.osk-toggle`, for RNote & XWayland apps), and offline NPU Dictation toggle (`org.lapis.npu-stt`).
- **On-Screen Keyboard sync (`lapis-osk-sync`):** always restores automatic mode when detaching the folio keyboard and suppresses the OSK during active microphone recording (`pactl list source-outputs short`) without reopening it when recording ends.
- **Additional `extra` packages:** `qbittorrent`, `lmms`, `moonlight-qt`, `vlc-plugin-ffmpeg`, `vlc-plugin-freetype`, `vlc-plugin-ass`, `vlc-plugin-dca`.

## Building
Same as upstream:
```bash
make builder
make plasma
```
