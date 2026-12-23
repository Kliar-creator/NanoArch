#!/usr/bin/env bash
# NanoArch live image customization (runs inside the airootfs chroot).
set -euo pipefail

# --- Files owned by package `filesystem` ------------------------------------
# mkarchiso copies airootfs BEFORE pacstrap installs packages, so these files
# must be written after package installation to avoid a pacman file conflict.
cat > /etc/fstab <<'EOF'
# NanoArch: volatile directories never touch the overlay/persistence snapshot.
# The USB data partition is intentionally NOT listed here: it is mounted only
# on demand by nanoarch-save and stays unmounted while the system is idle.
tmpfs  /tmp              tmpfs  rw,nosuid,nodev,mode=1777,size=50%  0 0
tmpfs  /var/tmp          tmpfs  rw,nosuid,nodev,mode=1777,size=10%  0 0
tmpfs  /home/nano/.cache tmpfs  rw,nosuid,nodev,mode=0700,uid=1000,gid=1000,size=25% 0 0
# Package archives are only a download cache: keep them in RAM so pacman does
# not write .pkg files into the persisted session on the USB stick.
tmpfs  /var/cache/pacman/pkg tmpfs rw,nosuid,nodev,mode=0755,size=25% 0 0
EOF

cat > /etc/hosts <<'EOF'
127.0.0.1 localhost
::1 localhost
127.0.1.1 nanoarch.localdomain nanoarch
EOF

cat > /etc/issue <<'EOF'
NanoArch Linux \r (\l)
EOF

cat > /usr/lib/os-release <<'EOF'
NAME="NanoArch"
PRETTY_NAME="NanoArch Linux"
ID=nanoarch
ID_LIKE=arch
BUILD_ID=rolling
ANSI_COLOR="38;2;77;166;255"
HOME_URL="https://archlinux.org/"
DOCUMENTATION_URL="https://wiki.archlinux.org/"
SUPPORT_URL="https://bbs.archlinux.org/"
BUG_REPORT_URL="https://gitlab.archlinux.org/archlinux/archiso/-/issues"
LOGO=nanoarch
EOF
ln -sfn ../usr/lib/os-release /etc/os-release

# --- pacman repositories ---------------------------------------------------
# The live root ships the stock /etc/pacman.conf (core/extra active, multilib
# commented out). Keep core/extra and also enable [multilib] so 32-bit packages
# can be installed. Mirrors are activated after pacstrap by the
# uncomment-mirrors pacman hook; pacman-init.service creates the keyring at boot.
sed -i '/^#\[multilib\]/,/^#Include/ s/^#//' /etc/pacman.conf

# --- Desktop defaults ------------------------------------------------------
# Make kitty the default terminal for QtXDG/LXQt (used by file manager, etc.).
mkdir -p /etc/xdg
printf 'TerminalEmulator=kitty.desktop\n' > /etc/xdg/lxqt-qtxdg.conf

# Select the black Openbox window theme for the desktop user.
if [ -f /etc/xdg/openbox/rc.xml ]; then
    mkdir -p /etc/skel/.config/openbox
    sed 's#<name>Clearlooks</name>#<name>NanoArch-Black</name>#' \
        /etc/xdg/openbox/rc.xml > /etc/skel/.config/openbox/rc.xml
fi

# --- Live user -------------------------------------------------------------
# Make sure all supplementary groups exist in a minimal base install.
for grp in wheel audio video optical storage input render power rfkill; do
    if ! getent group "$grp" >/dev/null; then
        groupadd -r "$grp"
    fi
done

if ! id -u nano >/dev/null 2>&1; then
    useradd -m -u 1000 -g users \
        -G wheel,audio,video,optical,storage,input,render,power,rfkill \
        -s /bin/bash nano
fi

echo 'nano:nanoarch' | chpasswd
passwd -l root >/dev/null 2>&1 || true

# Ensure the home directory has the skeleton configuration and is owned by nano.
mkdir -p /home/nano
cp -a /etc/skel/. /home/nano/
chown -R 1000:1000 /home/nano
chmod 700 /home/nano

# Sudoers drop-in permissions (also listed in profiledef.sh)
chmod 0750 /etc/sudoers.d
chmod 0440 /etc/sudoers.d/10-nano

# --- Enable services -------------------------------------------------------
systemctl enable NetworkManager.service
systemctl enable systemd-resolved.service
systemctl enable sddm.service
systemctl enable nanoarch-save.timer
systemctl enable nanoarch-shutdown-save.service
systemctl enable pacman-init.service

# Keep the live system lean: mask services that are not needed on the
# NanoArch desktop and only waste RAM / write logs.
systemctl mask systemd-homed.service systemd-homed-activate.service \
    systemd-nsresourced.service systemd-nsresourced.socket \
    systemd-userdbd.service systemd-userdbd.socket \
    systemd-networkd.service systemd-networkd.socket || true
systemctl disable NetworkManager-wait-online.service || true

# User units: PipeWire + WirePlumber (enabled globally, runs per user session)
systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service || true
