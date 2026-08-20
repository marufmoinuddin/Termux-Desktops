#!/data/data/com.termux/files/usr/bin/bash
#
# kde_plasma_native_install.sh
# Install KDE Plasma NATIVELY on Termux (no proot/chroot) for use with Termux:X11.
#
# Follows the repo's existing native-desktop conventions (see
# scripts/termux_native/startxfce4_termux.sh): pkg/apt based, Termux:X11 output,
# PulseAudio over TCP, no VNC.
#
# Packages cited in comments so the setup is reproducible.

set -e

echo "[*] Updating repositories and enabling x11-repo + tur-repo..."
pkg update -y
pkg upgrade -y
# termux-x11 packages live in x11-repo; Turnip/VirGL driver packages live in tur-repo.
pkg install -y x11-repo tur-repo
pkg update -y

echo "[*] Installing Termux:X11, PulseAudio and D-Bus..."
# termux-x11-nightly  : the X11 display server for Android (DRI3 capable).
# pulseaudio          : audio over TCP (module-native-protocol-tcp, PULSE_SERVER=127.0.0.1).
# dbus                : required by startplasma-x11 (dbus-launch).
pkg install -y termux-x11-nightly pulseaudio dbus

echo "[*] Installing KDE Plasma (minimal desktop set, NOT plasma-bigscreen)..."
# Minimal Plasma shell + a usable terminal/file-manager app set:
#   plasma-desktop plasma-workspace plasma-integration plasma-pa : the shell
#   kwin-x11 kdecoration breeze breeze-icons                     : window manager + theme
#   konsole dolphin kio-extras kde-cli-tools                     : core apps
#   xorg-setxkbmap xorg-xrandr openbox                           : xkb / display / light WM (for --konsole mode)
pkg install -y \
    plasma-desktop plasma-workspace plasma-integration plasma-pa \
    kwin-x11 kdecoration breeze breeze-icons \
    konsole dolphin kio-extras kde-cli-tools \
    xorg-setxkbmap xorg-xrandr openbox

# --- GPU: Adreno native Turnip + Zink ---------------------------------------
# Detect Adreno (Snapdragon) and install the native Vulkan/GL stack.
# CRITICAL: purge the old tur 'mesa-zink' package first — it conflicts with
# 'mesa' and ships a 2023 megadriver that breaks GL entirely
# (libGL error: failed to create dri screen). The correct native stack is
# mesa + mesa-vulkan-icd-freedreno (Turnip), driven through Zink.
gpu_blob="$(getprop ro.hardware 2>/dev/null) $(getprop ro.hardware.vulkan 2>/dev/null) \
          $(getprop ro.soc.model 2>/dev/null)"
if echo "$gpu_blob" | grep -qEiq "adreno|qcom|sm8[0-9]"; then
    echo "[*] Adreno detected — installing native Turnip + Zink GPU stack..."
    pkg remove -y mesa-zink 2>/dev/null || true
    pkg install -y mesa mesa-vulkan-icd-freedreno mesa-vulkan-icd-swrast \
        vulkan-loader-generic mesa-demos glmark2
    echo "[+] Native Adreno GPU acceleration ready (kdestart-native.sh zink)."
else
    echo "[*] Non-Adreno GPU — installing Mesa + VirGL fallback (virglrenderer-android, angle-android)..."
    pkg install -y mesa mesa-vulkan-icd-swrast \
        virglrenderer virglrenderer-android angle-android mesa-demos glmark2
fi

echo
echo "[+] KDE Plasma (native) installed."
echo "    Launch it with:  kdestart-native.sh [zink|virgl|software|--nogpu]"
