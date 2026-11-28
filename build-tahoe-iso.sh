#!/usr/bin/env bash
# TahoeLive: Debian 13 (trixie) live ISO, KDE Plasma 6, MacTahoe look,
# touchpad (libinput), Wi-Fi firmware + NetworkManager, Firefox.
#
# Run on Debian 13 (bare metal, VM, or `debian:trixie` container with --privileged)
#   sudo ./build-tahoe-iso.sh
# Output: ./tahoe-build/live-image-amd64.hybrid.iso
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run as root (sudo)."; exit 1; }

apt-get update
apt-get install -y live-build debootstrap git ca-certificates xorriso \
  squashfs-tools grub-pc-bin grub-efi-amd64-bin mtools dosfstools

WORK="$(pwd)/tahoe-build"
rm -rf "$WORK" && mkdir -p "$WORK" && cd "$WORK"

lb config \
  --distribution trixie \
  --architectures amd64 \
  --linux-flavours amd64 \
  --archive-areas "main contrib non-free non-free-firmware" \
  --debian-installer none \
  --binary-images iso-hybrid \
  --bootloaders "syslinux,grub-efi" \
  --apt-recommends true \
  --iso-application "TahoeLive" \
  --iso-volume "TAHOELIVE" \
  --bootappend-live "boot=live components quiet splash username=user hostname=tahoe locales=en_US.UTF-8 keyboard-layouts=us timezone=America/New_York"

# ---------------------------------------------------------------- packages
mkdir -p config/package-lists
cat > config/package-lists/tahoe.list.chroot <<'EOF'
# Desktop
kde-plasma-desktop
sddm
qt6-style-kvantum
qt5-style-kvantum
kvantum
fonts-inter
fonts-noto-color-emoji
kde-config-gtk-style
breeze-gtk-theme
dolphin
konsole
ark
okular
gwenview
spectacle
# Browser
firefox-esr
# Network / Wi-Fi
network-manager
network-manager-gnome
plasma-nm
wpasupplicant
wireless-regdb
iw
rfkill
bluez
# Firmware (Intel, Realtek, Atheros, Broadcom, MediaTek, etc.)
firmware-linux
firmware-iwlwifi
firmware-realtek
firmware-atheros
firmware-brcm80211
firmware-misc-nonfree
# Touchpad / input
xserver-xorg-input-libinput
libinput-tools
# Theme build deps
git
sassc
libglib2.0-dev-bin
libxml2-utils
libgtk-3-bin
EOF

# ------------------------------------------------- theme install (chroot hook)
mkdir -p config/hooks/live
cat > config/hooks/live/0100-tahoe-theme.hook.chroot <<'EOF'
#!/bin/bash
set -e
T=/tmp/tahoe && rm -rf $T && mkdir -p $T && cd $T

git clone --depth 1 https://github.com/vinceliuice/MacTahoe-kde.git
git clone --depth 1 https://github.com/vinceliuice/MacTahoe-icon-theme.git
git clone --depth 1 https://github.com/vinceliuice/MacTahoe-gtk-theme.git

# KDE: look-and-feel, Kvantum, Aurorae, colors, wallpapers, panel layouts (-> /usr)
( cd MacTahoe-kde && ./install.sh )

# SDDM login theme (what MacTahoe-kde/sddm/install.sh does, minus sudo)
SD=/usr/share/sddm/themes
for c in Light Dark; do
  rm -rf $SD/MacTahoe-$c
  cp -r MacTahoe-kde/sddm/MacTahoe-6.0 $SD/MacTahoe-$c
  cp MacTahoe-kde/sddm/images/Background-$c.jpeg $SD/MacTahoe-$c/Background.jpeg
  cp MacTahoe-kde/sddm/images/Preview-$c.jpeg    $SD/MacTahoe-$c/Preview.jpeg
  sed -i "/Name=/s/MacTahoe/MacTahoe-$c/;/Theme-Id=/s/MacTahoe/MacTahoe-$c/" $SD/MacTahoe-$c/metadata.desktop
  sed -i "s/MacTahoe/MacTahoe-$c/g" $SD/MacTahoe-$c/Main.qml
done

# Icons + cursors (-> /usr/share/icons)
( cd MacTahoe-icon-theme && ./install.sh )

# GTK theme for Firefox and other GTK apps (non-fatal if it fails)
( cd MacTahoe-gtk-theme && ./install.sh --silent-mode ) || echo "WARN: GTK theme install failed"

rm -rf $T
EOF
chmod +x config/hooks/live/0100-tahoe-theme.hook.chroot

# ---------------------------------------------------- system-wide config
mkdir -p config/includes.chroot/etc/sddm.conf.d \
         config/includes.chroot/etc/X11/xorg.conf.d \
         config/includes.chroot/etc/skel/.config/Kvantum

# Login: MacTahoe SDDM theme + autologin into Plasma (Wayland) as live user
cat > config/includes.chroot/etc/sddm.conf.d/10-tahoe.conf <<'EOF'
[Theme]
Current=MacTahoe-Dark

[Autologin]
User=user
Session=plasma.desktop
Relogin=false
EOF

# Touchpad defaults (X11 sessions; Wayland uses KWin's own libinput settings below)
cat > config/includes.chroot/etc/X11/xorg.conf.d/40-libinput-touchpad.conf <<'EOF'
Section "InputClass"
    Identifier "libinput touchpad tahoe"
    MatchIsTouchpad "on"
    MatchDriver "libinput"
    Option "Tapping" "on"
    Option "NaturalScrolling" "on"
    Option "DisableWhileTyping" "on"
    Option "ClickMethod" "clickfinger"
EndSection
EOF

# Per-user defaults, copied to ~/ for the live user
S=config/includes.chroot/etc/skel/.config
echo -e "[General]\ntheme=MacTahoeDark" > $S/Kvantum/kvantum.kvconfig

cat > $S/kdeglobals <<'EOF'
[General]
ColorScheme=MacTahoeDark
font=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
menuFont=Inter,10,-1,5,400,0,0,0,0,0,0,0,0,0,0,1
toolBarFont=Inter,9,-1,5,400,0,0,0,0,0,0,0,0,0,0,1

[Icons]
Theme=MacTahoe-dark

[KDE]
LookAndFeelPackage=com.github.vinceliuice.MacTahoe-Dark
widgetStyle=kvantum-dark
EOF

cat > $S/kcminputrc <<'EOF'
[Mouse]
cursorTheme=MacTahoe-dark
EOF

cat > $S/kwinrc <<'EOF'
[Plugins]
blurEnabled=true
contrastEnabled=true
wobblywindowsEnabled=false

[org.kde.kdecoration2]
BorderSize=Tiny
ButtonsOnLeft=XAI
ButtonsOnRight=
library=org.kde.kwin.aurorae
theme=__aurorae__svg__MacTahoe-Dark
EOF

cat > $S/plasmarc <<'EOF'
[Theme]
name=MacTahoe-Dark
EOF

# Touchpad tap-to-click + natural scroll on Wayland: applied once at login.
mkdir -p config/includes.chroot/etc/skel/.config/autostart
cat > config/includes.chroot/etc/skel/.config/autostart/tahoe-first-run.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Tahoe first run
Exec=/usr/local/bin/tahoe-first-run
X-KDE-autostart-phase=2
EOF

mkdir -p config/includes.chroot/usr/local/bin
cat > config/includes.chroot/usr/local/bin/tahoe-first-run <<'EOF'
#!/bin/bash
# Run once per session: set wallpaper and enable tap-to-click / natural scrolling
# for every touchpad via KWin's D-Bus API (works on Wayland).
sleep 5
plasma-apply-wallpaperimage /usr/share/wallpapers/MacTahoe-Dark/contents/images/3840x2160.jpeg 2>/dev/null || true
for d in $(qdbus6 org.kde.KWin /org/kde/KWin/InputDevice org.kde.KWin.InputDeviceManager.devicesSysNames 2>/dev/null); do
  p=/org/kde/KWin/InputDevice/$d
  [ "$(qdbus6 org.kde.KWin $p org.kde.KWin.InputDevice.touchpad 2>/dev/null)" = "true" ] || continue
  qdbus6 org.kde.KWin $p org.kde.KWin.InputDevice.tapToClick true 2>/dev/null || true
  qdbus6 org.kde.KWin $p org.kde.KWin.InputDevice.naturalScroll true 2>/dev/null || true
done
EOF
chmod +x config/includes.chroot/usr/local/bin/tahoe-first-run

# NetworkManager owns Wi-Fi
mkdir -p config/includes.chroot/etc/NetworkManager/conf.d
printf '[main]\nplugins=ifupdown,keyfile\n\n[device]\nwifi.scan-rand-mac-address=yes\n' \
  > config/includes.chroot/etc/NetworkManager/conf.d/10-tahoe.conf

# ------------------------------------------------------------------- build
lb build 2>&1 | tee build.log

ls -lh ./*.iso
echo "Done. Write it to USB with:  sudo dd if=live-image-amd64.hybrid.iso of=/dev/sdX bs=4M status=progress oflag=sync"
