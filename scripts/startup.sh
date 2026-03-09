#!/bin/bash
set -e

echo "========================================="
echo "  飞连 VPN 代理容器启动中..."
echo "========================================="

APP_USER="feilian"
APP_HOME="/home/${APP_USER}"

# -------------------------------------------
# 1. 配置 VNC 密码
# -------------------------------------------
mkdir -p "${APP_HOME}/.vnc"
echo "${VNC_PASSWORD:-changeme}" | vncpasswd -f > "${APP_HOME}/.vnc/passwd"
chmod 600 "${APP_HOME}/.vnc/passwd"
chown -R "${APP_USER}:${APP_USER}" "${APP_HOME}/.vnc"

# -------------------------------------------
# 2. 配置 VNC xstartup（启动 XFCE 桌面）
# -------------------------------------------
cat > "${APP_HOME}/.vnc/xstartup" <<'XSTART'
#!/bin/sh
unset SESSION_MANAGER
unset DBUS_SESSION_BUS_ADDRESS
export DISPLAY=:1
exec dbus-launch --exit-with-session startxfce4
XSTART
chmod +x "${APP_HOME}/.vnc/xstartup"
chown "${APP_USER}:${APP_USER}" "${APP_HOME}/.vnc/xstartup"

# -------------------------------------------
# 3. 创建飞连 VPN 启动包装脚本和桌面快捷方式
#    通过 dbus-launch 和软件渲染降低 Electron 白屏概率
# -------------------------------------------
cat > /usr/local/bin/feilian-ui <<'LAUNCHER'
#!/bin/bash
set -euo pipefail

export DISPLAY="${DISPLAY:-:1}"
export NODE_ENV=production
export GDK_BACKEND=x11
export LIBGL_ALWAYS_SOFTWARE=1
export MESA_LOADER_DRIVER_OVERRIDE=llvmpipe
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/runtime-root}"

mkdir -p "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"

APP_BIN="/opt/apps/com.volcengine.feilian/files/corplink"
APP_ARGS=(
  --no-sandbox
  --disable-gpu
  --disable-gpu-sandbox
  --disable-software-rasterizer
  --disable-dev-shm-usage
  --use-gl=swiftshader
)

if command -v dbus-launch >/dev/null 2>&1; then
  exec dbus-launch --exit-with-session "${APP_BIN}" "${APP_ARGS[@]}" >>/var/log/feilian-ui.log 2>&1
fi

exec "${APP_BIN}" "${APP_ARGS[@]}" >>/var/log/feilian-ui.log 2>&1
LAUNCHER
chmod +x /usr/local/bin/feilian-ui

cat > /usr/local/bin/feilian-service <<'SERVICE'
#!/bin/bash
set -euo pipefail

mkdir -p /opt/apps/com.volcengine.feilian/files/logs

if command -v dnsmasq >/dev/null 2>&1; then
  if ! pgrep -x dnsmasq >/dev/null 2>&1; then
    dnsmasq \
      --no-resolv \
      --no-hosts \
      --bind-interfaces \
      --pid-file=/var/run/NetworkManager/dnsmasq.pid \
      --listen-address=127.0.1.1 \
      --cache-size=400 \
      --conf-file=/dev/null \
      --conf-dir=/etc/NetworkManager/dnsmasq.d \
      >>/opt/apps/com.volcengine.feilian/files/logs/dnsmasq.log 2>&1 &
  fi
fi

exec /opt/apps/com.volcengine.feilian/files/corplink-service >>/var/log/feilian-service.log 2>&1
SERVICE
chmod +x /usr/local/bin/feilian-service

mkdir -p "${APP_HOME}/Desktop"
cat > "${APP_HOME}/Desktop/corplink.desktop" <<'DESKTOP'
[Desktop Entry]
Name[zh_CN]=飞连
Name=FeiLian
Exec=/usr/local/bin/feilian-ui
Terminal=false
Type=Application
Icon=corplink
StartupWMClass=FeiLian
MimeType=x-scheme-handler/corplink;x-scheme-handler/feilian;x-scheme-handler/seal;
Categories=Utility;
DESKTOP
chmod +x "${APP_HOME}/Desktop/corplink.desktop" 2>/dev/null || true
chown -R "${APP_USER}:${APP_USER}" "${APP_HOME}/Desktop"

# -------------------------------------------
# 4. 确保 TUN 设备存在（VPN 隧道需要）
# -------------------------------------------
if [ ! -c /dev/net/tun ]; then
    mkdir -p /dev/net
    mknod /dev/net/tun c 10 200
    chmod 666 /dev/net/tun
fi

# -------------------------------------------
# 5. 生成 gost SOCKS5 启动脚本
#    支持可选的用户名密码认证
# -------------------------------------------
cat > /etc/gost-cmd.sh <<'SCRIPT'
#!/bin/bash
GOST_LISTEN="socks5://"
if [ -n "${SOCKS5_USER}" ] && [ -n "${SOCKS5_PASS}" ]; then
    GOST_LISTEN="socks5://${SOCKS5_USER}:${SOCKS5_PASS}@"
fi
GOST_LISTEN="${GOST_LISTEN}:${SOCKS5_PORT:-1080}"
exec /usr/local/bin/gost -L "${GOST_LISTEN}"
SCRIPT
chmod +x /etc/gost-cmd.sh

# -------------------------------------------
# 6. 通过 supervisord 启动所有服务
# -------------------------------------------
echo "[*] VNC:    端口 ${VNC_PORT:-5901}"
echo "[*] noVNC:  端口 ${NOVNC_PORT:-6080} (http)"
echo "[*] SOCKS5: 端口 ${SOCKS5_PORT:-1080}"
echo "========================================="

exec /usr/bin/supervisord -c /etc/supervisord.conf
