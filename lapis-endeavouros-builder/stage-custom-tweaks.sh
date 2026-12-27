#!/usr/bin/env bash
# Stage generic TB520FU (lapis) Plasma desktop enhancements into $ROOTFS_DIR.
# Contains zero personal/user data: no usernames, hashes, keys, IPs, or SSIDs.
set -euo pipefail

ROOTFS_DIR="${1:?usage: stage-custom-tweaks.sh <rootfs-dir>}"
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
OV="$SCRIPT_DIR/custom-overlay"

echo "### Staging custom TB520FU Plasma tweaks..."

# 1. Copy overlay files (binaries, systemd units, udev/modprobe, /etc/skel, lockscreen QML)
if [[ -d "$OV" ]]; then
    cp -a "$OV/." "$ROOTFS_DIR/"
fi

# Ensure executables have +x
chmod 0755 \
    "$ROOTFS_DIR/usr/local/bin/tb520fu-hotkeys" \
    "$ROOTFS_DIR/usr/local/bin/lapis-verify-pin" \
    "$ROOTFS_DIR/usr/local/bin/lapis-set-pin" \
    "$ROOTFS_DIR/usr/local/bin/lapis-sddm-idle" \
    "$ROOTFS_DIR/usr/local/bin/lapis-osk-sync" \
    "$ROOTFS_DIR/usr/local/bin/lapis-npu-stt" \
    "$ROOTFS_DIR/usr/lib/dri/vpu_drv_video.so" \
    "$ROOTFS_DIR/usr/local/lib/qt6/plugins/ksystemstats/ksystemstats_plugin_gpu.so" 2>/dev/null || true

# 2. Enable TB520FU top-row hotkey & VT-switch daemon and SDDM battery idle poweroff at boot
mkdir -p "$ROOTFS_DIR/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/tb520fu-hotkeys.service \
    "$ROOTFS_DIR/etc/systemd/system/multi-user.target.wants/tb520fu-hotkeys.service"
ln -sf /etc/systemd/system/lapis-sddm-idle.service \
    "$ROOTFS_DIR/etc/systemd/system/multi-user.target.wants/lapis-sddm-idle.service"

# 3. Large HiDPI console font (readable on 2944x1840 panel)
if [[ -f "$ROOTFS_DIR/etc/vconsole.conf" ]]; then
    if ! grep -q '^FONT=' "$ROOTFS_DIR/etc/vconsole.conf"; then
        echo 'FONT=solar24x32' >> "$ROOTFS_DIR/etc/vconsole.conf"
    fi
else
    printf 'KEYMAP=us\nFONT=solar24x32\n' > "$ROOTFS_DIR/etc/vconsole.conf"
fi

# 4. SDDM boot screen: password-only (remove fingerprint button & pam_fprintd)
if [[ -f "$ROOTFS_DIR/etc/pam.d/sddm" ]]; then
    python3 - "$ROOTFS_DIR/etc/pam.d/sddm" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
out = []
for line in p.read_text(encoding="utf-8").splitlines(keepends=True):
    if "pam_fprintd.so" in line:
        continue
    if "pam_unix.so" in line and "success=2 new_authtok_reqd=2" in line:
        line = line.replace("success=2 new_authtok_reqd=2", "success=1 new_authtok_reqd=1")
    out.append(line)
p.write_text("".join(out), encoding="utf-8")
PY
fi

SDDM_LOGIN_QML="$ROOTFS_DIR/usr/share/sddm/themes/lapis-breeze/Login.qml"
if [[ -f "$SDDM_LOGIN_QML" ]]; then
    python3 - "$SDDM_LOGIN_QML" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
target = """
    PlasmaComponents3.Button {
        Layout.fillWidth: true
        text: "Use fingerprint"
        visible: passwordBox.visible
        enabled: !root.showUsernamePrompt || userNameInput.text.length > 0
        onClicked: startLogin(true)
    }
"""
if target in text:
    p.write_text(text.replace(target, "\n", 1), encoding="utf-8")
PY
fi

# 5. Fingerprint with password fallback for sudo (timeout=10)
if [[ -f "$ROOTFS_DIR/etc/pam.d/sudo" ]] && ! grep -q 'pam_fprintd.so' "$ROOTFS_DIR/etc/pam.d/sudo"; then
    sed -i '1a auth\t\tsufficient\tpam_fprintd.so timeout=10' "$ROOTFS_DIR/etc/pam.d/sudo"
fi

# 6. Lock-screen PAM: support optional numeric PIN (falls through to password if unset)
cat > "$ROOTFS_DIR/etc/pam.d/kde" <<'EOF'
#%PAM-1.0

auth       sufficient                  pam_exec.so expose_authtok quiet /usr/local/bin/lapis-verify-pin
auth       include                     system-local-login

account    include                     system-local-login

password   include                     system-local-login

session    include                     system-local-login
EOF

# 7. Patch LockScreenUi.qml so the clock stays nicely centered at top when idle
LOCK_UI="$ROOTFS_DIR/usr/share/plasma/shells/org.kde.plasma.desktop/contents/lockscreen/LockScreenUi.qml"
if [[ -f "$LOCK_UI" ]]; then
    python3 - "$LOCK_UI" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
old = "            y: (mainBlock.userList.y + mainStack.y)/2 - height/2"
new = "            y: lockScreenRoot.uiVisible ? Math.max(Kirigami.Units.gridUnit, (mainBlock.userList.y + mainStack.y) / 2 - height / 2) : lockScreenRoot.height * 0.24 - height / 2"
if old in text:
    p.write_text(text.replace(old, new, 1), encoding="utf-8")
PY
fi

# 8. Default auto-brightness OFF while still seeding the full 15-point Android curve
AUTOBRIGHT="$ROOTFS_DIR/usr/bin/lapis-kwin-autobright"
if [[ -f "$AUTOBRIGHT" ]]; then
    python3 - "$AUTOBRIGHT" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
text = p.read_text(encoding="utf-8")
old = '        if "automaticBrightness" not in entry:\n            entry["automaticBrightness"] = True'
new = '        if "automaticBrightness" not in entry:\n            entry["automaticBrightness"] = False'
if old in text:
    p.write_text(text.replace(old, new, 1), encoding="utf-8")
PY
fi

echo "### Custom TB520FU Plasma tweaks staged."
