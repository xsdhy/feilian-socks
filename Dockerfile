FROM --platform=linux/amd64 fedora:38

LABEL maintainer="vpn-proxy"
LABEL description="XFCE desktop with VPN client + gost SOCKS5 proxy"

# 环境变量配置
ENV DISPLAY=:1
ENV VNC_PORT=5901
ENV NOVNC_PORT=6080
ENV SOCKS5_PORT=1080
ENV VNC_RESOLUTION=1280x720
ENV VNC_PASSWORD=changeme

# ============================================
# 1. 安装 XFCE 桌面环境 + VNC + 工具
# ============================================
RUN dnf install -y --setopt=install_weak_deps=False \
    # XFCE 桌面环境（完整桌面支持）
    @xfce-desktop-environment \
    xterm \
    # VNC 服务器（远程桌面访问）
    tigervnc-server \
    # noVNC（浏览器访问 VNC）
    novnc \
    python3-websockify \
    # X11 / dbus 依赖
    dbus-x11 \
    xorg-x11-xinit \
    xdotool \
    # Electron / GUI 依赖（飞连客户端需要）
    gtk3 \
    libnotify \
    nss \
    libXScrnSaver \
    libappindicator-gtk3 \
    libindicator-gtk3 \
    mesa-libgbm \
    alsa-lib \
    # 网络工具
    iproute \
    iptables \
    net-tools \
    procps-ng \
    dnsmasq \
    # 实用工具
    wget \
    curl \
    ca-certificates \
    supervisor \
    && dnf clean all \
    && rm -rf /var/cache/dnf

RUN useradd -m -s /bin/bash feilian

# ============================================
# 2. 安装 gost（SOCKS5 代理服务器）
# ============================================
ARG GOST_VERSION=2.12.0
RUN curl -fsSL "https://github.com/ginuerzh/gost/releases/download/v${GOST_VERSION}/gost_${GOST_VERSION}_linux_amd64.tar.gz" \
    -o /tmp/gost.tar.gz \
    && tar -xzf /tmp/gost.tar.gz -C /tmp/ \
    && mv /tmp/gost /usr/local/bin/gost \
    && chmod +x /usr/local/bin/gost \
    && rm -rf /tmp/gost*

# ============================================
# 3. 安装飞连 VPN 客户端
#    将 .rpm 文件放在构建上下文中
# ============================================
COPY feilian*.rpm /tmp/feilian.rpm
RUN rpm -ivh --nodeps /tmp/feilian.rpm \
    && rm -f /tmp/feilian.rpm

# ============================================
# 4. 复制配置文件
# ============================================
COPY config/supervisord.conf /etc/supervisord.conf
COPY scripts/startup.sh /startup.sh
RUN chmod +x /startup.sh

# 暴露端口：VNC / noVNC / SOCKS5
EXPOSE 5901 6080 1080

# 健康检查：确保 SOCKS5 端口正在监听
HEALTHCHECK --interval=30s --timeout=5s --retries=3 \
    CMD ss -tlnp | grep -q ":${SOCKS5_PORT}" || exit 1

CMD ["/startup.sh"]
