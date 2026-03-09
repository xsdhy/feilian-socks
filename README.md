# 飞连 VPN SOCKS5 代理容器

在 Docker 中运行 XFCE 桌面环境，安装飞连 VPN GUI 客户端 + gost SOCKS5 代理，让宿主机和局域网设备通过 SOCKS5 代理访问 VPN 内网资源。

## 架构

```
┌─────────────────────────────────────────────────┐
│  Docker Container (Fedora 38 + XFCE4)          │
│                                                 │
│  ┌──────────┐    ┌──────────┐    ┌───────────┐  │
│  │  XFCE4   │    │  飞连    │    │   gost    │  │
│  │ Desktop  │───▶│ VPN GUI  │───▶│  SOCKS5   │  │
│  │ (via VNC)│    │          │    │  :1080    │  │
│  └──────────┘    └──────────┘    └─────┬─────┘  │
│                       │                │        │
│                  TUN Device        0.0.0.0      │
│                  (VPN隧道)        (对外监听)     │
└───────────────────────┼────────────────┼────────┘
                        │                │
                   VPN 内网         宿主机/局域网
                                        │
                              socks5://localhost:11080
```

## 快速开始

### 1. 准备飞连 RPM 包

将飞连的 `.rpm` 安装包放到项目根目录下：

```bash
# 文件名需匹配 feilian*.rpm
cp /path/to/feilian-xxx.rpm ./feilian.rpm
```

### 2. 配置环境变量

```bash
cp env.example .env
# 编辑 .env，至少修改 VNC_PASSWORD
```

### 3. 构建 & 启动

```bash
docker compose up -d --build
```

### 4. 首次配置 VPN

通过 VNC 连接到容器桌面，登录飞连：

- **浏览器方式（推荐）**：打开 `http://localhost:6080`
- **VNC 客户端方式**：连接 `localhost:5901`，输入 VNC 密码

在 XFCE 桌面中双击飞连图标，完成登录和 VPN 连接。

### 5. 使用 SOCKS5 代理

VPN 连接成功后，宿主机即可通过 SOCKS5 代理访问 VPN 内网：

```bash
# 测试代理是否生效（注意端口是 11080）
curl -x socks5://localhost:11080 https://httpbin.org/ip

# 配置应用使用代理
export http_proxy=socks5://localhost:11080
export https_proxy=socks5://localhost:11080
```

## 项目结构

```
feilian-socks/
├── Dockerfile                   # 容器镜像定义（Fedora 38 + XFCE4 + 飞连 + gost）
├── docker-compose.yml           # Docker Compose 配置
├── env.example                  # 环境变量模板
├── .env                         # 环境变量配置（需自行创建）
├── README.md                    # 项目文档
├── feilian.rpm                  # 飞连 VPN 客户端安装包（需自行下载）
├── config/
│   └── supervisord.conf         # Supervisor 进程管理配置
└── scripts/
    └── startup.sh               # 容器启动脚本
```

## 配置说明

| 变量 | 默认值 | 说明 |
|------|--------|------|
| `VNC_PASSWORD` | `changeme` | VNC 连接密码 |
| `VNC_RESOLUTION` | `1280x720` | 桌面分辨率 |
| `VNC_PORT` | `5901` | VNC 协议端口 |
| `NOVNC_PORT` | `6080` | noVNC 网页端口 |
| `SOCKS5_PORT` | `1080` | SOCKS5 代理端口（容器内） |
| `SOCKS5_HOST_PORT` | `11080` | SOCKS5 代理端口（宿主机） |
| `SOCKS5_USER` | 空 | SOCKS5 认证用户名（留空=无认证） |
| `SOCKS5_PASS` | 空 | SOCKS5 认证密码 |

## 常用命令

```bash
# 启动容器
docker compose up -d

# 停止容器
docker compose down

# 查看容器日志
docker compose logs -f

# 查看服务状态
docker exec vpn-proxy supervisorctl status

# 查看 gost 日志
docker exec vpn-proxy cat /var/log/gost.log

# 查看 VNC 日志
docker exec vpn-proxy cat /var/log/vnc.log

# 进入容器 shell
docker exec -it vpn-proxy bash

# 查看容器内网络状态
docker exec vpn-proxy ip route
docker exec vpn-proxy ss -tlnp

# 重启 gost（不重启整个容器）
docker exec vpn-proxy supervisorctl restart gost

# 重启 VNC 服务
docker exec vpn-proxy supervisorctl restart vncserver

# 重建镜像（更新飞连版本后）
docker compose up -d --build --force-recreate
```

## 故障排查

### 飞连界面全白或无法启动

**现象**：双击飞连图标后，窗口全白或无响应。

**原因**：Electron 应用在 VNC 环境中需要特殊的启动参数。

**解决方法**：容器启动时会生成 `/usr/local/bin/feilian-ui` 包装脚本，并通过它启动飞连。这个脚本会：
- 使用 `dbus-launch --exit-with-session` 拉起独立的桌面会话总线
- 强制 Electron 使用 X11 + 软件渲染
- 将启动日志写入 `/var/log/feilian-ui.log`

当前包装脚本使用了以下兼容参数：
- `--no-sandbox`：Docker 容器必需
- `--disable-gpu`：禁用 GPU 加速
- `--disable-gpu-sandbox`：避免 GPU sandbox 异常
- `--disable-software-rasterizer`：禁用异常的软件光栅路径
- `--disable-dev-shm-usage`：避免共享内存问题
- `--use-gl=swiftshader`：强制使用 SwiftShader 软件渲染

如果仍有问题，可以在终端中手动启动查看错误信息：
```bash
docker exec -it vpn-proxy bash
/usr/local/bin/feilian-ui

# 查看飞连启动日志
tail -f /var/log/feilian-ui.log
```

### SOCKS5 代理不通

**现象**：VPN 已连接，但 `curl -x socks5://localhost:11080` 超时或失败。

**原因**：飞连连接 VPN 后修改了容器内默认路由，导致 gost 监听的端口从宿主机不可达。

**解决方法**：在容器内添加一条路由，保证到 Docker 网关的流量不走 VPN：

```bash
# 查看 docker 网关 IP（通常是 172.17.0.1）
docker exec vpn-proxy ip route | grep default

# 添加回程路由
docker exec vpn-proxy ip route add 172.17.0.0/16 via 172.17.0.1 dev eth0
```

如果需要持久化，将路由命令加到 `startup.sh` 中。

### VNC 服务启动失败

**现象**：容器启动后 vncserver 状态为 BACKOFF 或 STARTING。

**原因**：VNC 锁文件残留导致无法启动。

**解决方法**：
```bash
# 清理锁文件
docker exec vpn-proxy rm -f /tmp/.X1-lock /tmp/.X11-unix/X1

# 重启容器
docker compose restart
```

### noVNC 页面打不开

**现象**：访问 `http://localhost:6080` 无响应。

**原因**：websockify 服务未正常运行。

**解决方法**：
```bash
# 检查服务状态
docker exec vpn-proxy supervisorctl status

# 手动重启 noVNC
docker exec vpn-proxy supervisorctl restart novnc
```

### VPN 隧道建不起来

**现象**：飞连提示无法创建 TUN 设备或连接失败。

**原因**：TUN 设备不存在或权限不足。

**解决方法**：
```bash
# 确认 TUN 设备存在
docker exec vpn-proxy ls -la /dev/net/tun

# 确认 IP 转发已启用
docker exec vpn-proxy cat /proc/sys/net/ipv4/ip_forward
# 应输出 1
```

如果 TUN 设备不存在或 VPN 打开 TUN 时报 `EPERM`，检查 `docker-compose.yml` 中的配置：
- `devices: - /dev/net/tun:/dev/net/tun`
- `cap_add: - NET_ADMIN`

## 技术细节

### 为什么选择 XFCE4 而不是 Fluxbox？

飞连是基于 Electron 的应用，需要完整的桌面环境支持。XFCE4 提供：
- 完整的 GTK3 支持
- 更好的 Electron 应用兼容性
- 桌面图标和文件管理器
- 更友好的用户体验

### 容器内的进程管理

使用 Supervisor 管理三个核心服务：
1. **vncserver**：TigerVNC 服务器，提供远程桌面访问
2. **novnc**：WebSocket 代理，将 VNC 协议转换为浏览器可访问的 WebSocket
3. **gost**：SOCKS5 代理服务器，对外暴露代理端口

### 网络架构

```
宿主机 :11080 (SOCKS5)
    ↓
容器 eth0 :1080 (gost 监听)
    ↓
容器 tun0 (飞连 VPN 隧道)
    ↓
VPN 内网资源
```

## 安全建议

1. **修改 VNC 密码**：默认密码 `changeme` 仅用于测试，生产环境务必修改
2. **SOCKS5 认证**：如果端口暴露到非本机，务必设置 `SOCKS5_USER` 和 `SOCKS5_PASS`
3. **端口绑定**：生产环境建议将端口绑定到 `127.0.0.1`：
   ```yaml
   ports:
     - "127.0.0.1:5901:5901"
     - "127.0.0.1:6080:6080"
     - "127.0.0.1:11080:11080"
   ```
4. **VPN 稳定后关闭 VNC**：日常使用只需 SOCKS5 端口，VNC 端口可以按需开关
5. **定期更新**：及时更新飞连客户端和基础镜像

## 许可证

本项目仅供学习和个人使用。飞连 VPN 客户端版权归字节跳动所有。

## 常见问题

**Q: 为什么使用 Fedora 38 而不是 Ubuntu？**
A: 飞连官方提供的是 RPM 包，Fedora 对 RPM 包支持更好。

**Q: 可以在 ARM Mac 上运行吗？**
A: 可以，Dockerfile 中已指定 `--platform=linux/amd64`，会通过 Rosetta 模拟运行。

**Q: SOCKS5 代理支持 UDP 吗？**
A: gost 默认只支持 TCP，如需 UDP 需要额外配置。

**Q: 可以同时连接多个 VPN 吗？**
A: 不建议，容器内路由表会冲突。如需多个 VPN，建议运行多个容器实例。
