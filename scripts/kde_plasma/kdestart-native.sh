#!/data/data/com.termux/files/usr/bin/bash
#
# kdestart-native.sh
# Launch native KDE Plasma on Termux:X11 (no proot/chroot).
#
# Usage:
#   kdestart-native.sh [zink|virgl|software|--nogpu] [--konsole]
#
#   zink      Adreno native: Turnip(Vulkan) + Zink(GL-over-Vulkan)
#             -> mesa-vulkan-icd-freedreno + GALLIUM_DRIVER=zink
#   virgl     Mali/MediaTek/others: virpipe passthrough
#             -> virgl_test_server_android + GALLIUM_DRIVER=virpipe
#   software  llvmpipe diagnostic (no GPU)
#   --nogpu   alias for software
#   --konsole launch a single Konsole window under a light Openbox WM
#
# GPU auto-detect (getprop) when no explicit mode is passed.
# Follows the repo's native-launch conventions (startxfce4_termux.sh).

set -u

GPU_MODE="software"          # default: software until a driver stack is chosen
RUN_KONSOLE_ONLY=0

# --- arg parse -------------------------------------------------------------
for arg in "$@"; do
    case "$arg" in
        zink|virgl|software) GPU_MODE="$arg" ;;
        --nogpu)             GPU_MODE="software" ;;
        --konsole)           RUN_KONSOLE_ONLY=1 ;;
        --help|-h)
            grep '^#' "$0" | head -n 20
            exit 0 ;;
        *) echo "kdestart-native.sh: unknown option '$arg'" >&2; exit 1 ;;
    esac
done

# --- GPU auto-detect (only when not explicitly requested) -------------------
detect_gpu_mode() {
    local blob
    blob="$(getprop ro.hardware 2>/dev/null) $(getprop ro.hardware.vulkan 2>/dev/null) \
            $(getprop ro.soc.model 2>/dev/null) $(getprop ro.board.platform 2>/dev/null)"
    if echo "$blob" | grep -qEiq "adreno|qcom|sm8[0-9]|sm[0-9]"; then
        echo "zink"
    elif echo "$blob" | grep -qEiq "mali|mt[0-9]{4}|xclipse|powervr"; then
        echo "virgl"
    else
        echo "software"
    fi
}

if [ "$GPU_MODE" = "software" ] && [ "$RUN_KONSOLE_ONLY" -eq 0 ]; then
    # only auto-pick a GPU mode for the full desktop; --konsole stays light
    GPU_MODE="$(detect_gpu_mode)"
fi

echo "[*] kdestart-native.sh — GPU mode: $GPU_MODE"

# Kill open X11 processes
kill -9 "$(pgrep -f "termux.x11" 2>/dev/null)" 2>/dev/null

# Enable PulseAudio over Network (module-native-protocol-tcp, PULSE_SERVER=127.0.0.1)
pulseaudio --start --load="module-native-protocol-tcp auth-ip-acl=127.0.0.1 auth-anonymous=1" --exit-idle-time=-1

# Prepare termux-x11 session
export XDG_RUNTIME_DIR=${TMPDIR}
termux-x11 :0 >/dev/null &

# Wait a bit until termux-x11 gets started.
sleep 3

# Launch Termux X11 main activity
am start --user 0 -n com.termux.x11/com.termux.x11.MainActivity > /dev/null 2>&1
sleep 1

# Set audio server
export PULSE_SERVER=127.0.0.1

# --- GPU acceleration env ---------------------------------------------------
# KWin's GL compositor is unreliable through Zink on Adreno — force the
# XRender/QPainter compositor so the shell always renders (KWIN_COMPOSE=Q).
case "$GPU_MODE" in
    zink)
        # Adreno native Turnip+Zink. Requires: mesa-vulkan-icd-freedreno (Turnip ICD).
        export GALLIUM_DRIVER=zink
        export MESA_NO_ERROR=1
        export MESA_GL_VERSION_OVERRIDE=4.3COMPAT
        export MESA_GLES_VERSION_OVERRIDE=3.2
        export VK_ICD_FILENAMES="$PREFIX/share/vulkan/icd.d/freedreno_icd.aarch64.json"
        export TU_DEBUG=noconform
        export vblank_mode=0
        export KWIN_COMPOSE=Q
        ;;
    virgl)
        # VirGL passthrough. Requires: virglrenderer-android (+ angle-android for ANGLE).
        # Start the virgl test server (EGL surfaceless + GLES) before Plasma launches,
        # so GALLIUM_DRIVER=virpipe below can actually reach the GPU.
        export GALLIUM_DRIVER=virpipe
        export MESA_NO_ERROR=1
        export MESA_GL_VERSION_OVERRIDE=4.3COMPAT
        export MESA_GLES_VERSION_OVERRIDE=3.2
        export LIBGL_DRI3_DISABLE=1
        export VIRGL_GPU_NUM=1
        export KWIN_COMPOSE=Q
        pkill -f virgl_test_server 2>/dev/null
        virgl_test_server_android --use-egl-surfaceless --use-gles >/dev/null 2>&1 &
        sleep 1
        ;;
    software)
        # llvmpipe software rendering — diagnostics only.
        export GALLIUM_DRIVER=llvmpipe
        export LIBGL_ALWAYS_SOFTWARE=1
        export KWIN_COMPOSE=Q
        ;;
esac

# --- Launch -----------------------------------------------------------------
if [ "$RUN_KONSOLE_ONLY" -eq 1 ]; then
    echo "[*] Launching Konsole-only session under Openbox..."
    # Openbox gives the app a window border/title (a bare app is a tiny non-resizable window).
    # qt6ct supplies Qt theming outside a full Plasma session.
    env DISPLAY=:0 QT_QPA_PLATFORMTHEME=qt6ct dbus-launch --exit-with-session sh -c 'openbox & sleep 1 && konsole --nofork' > /dev/null 2>&1 &
else
    echo "[*] Launching KDE Plasma session..."
    # Run Plasma on display :0 via dbus-launch (required by startplasma-x11).
    env DISPLAY=:0 dbus-launch --exit-with-session startplasma-x11 > /dev/null 2>&1 &
fi

exit 0
