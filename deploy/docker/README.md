# Ubuntu Docker 部署

Host 和 Relay 使用同一个镜像。Host 运行 Agent，Relay 为其他主机提供中继。两种角色可以分别启动，也可以在同一台 Ubuntu 服务器运行。需要 Docker Engine 和 Docker Compose 插件。发布镜像支持 `linux/amd64` 和 `linux/arm64`。

## 启动

从 GitHub Release 下载 Docker Compose 部署包并解压，进入解压后的目录。使用仓库源码时，进入 `deploy/docker`。

```bash
install -m 600 docker.env.example .env
```

首次启动中继前，执行两次 `openssl rand -hex 32`，把生成的不同密钥分别填到 `.env` 的 `REMOTEAI_RELAY_ADMIN_TOKEN` 和 `REMOTEAI_RELAY_HOST_SECRET`。只运行主机时，这两项可以留空。

```bash
# 主机
docker compose up -d --wait host

# 中继
docker compose up -d --wait relay

# 同时启动两者
docker compose up -d --wait host relay
```

Compose 从 GHCR 拉取 `ghcr.io/xiaoshijourney/remotaisync:v1.0.10`。离线部署时，下载与服务器架构对应的镜像归档，导入后使用 `--pull never` 启动所需服务。例如，x86-64 服务器启动中继时执行以下命令。

```bash
docker image load -i RemoteAISync-Docker-v1.0.10-linux-amd64.tar.gz
docker compose up -d --wait --pull never relay
```

从源码构建时，在仓库的 `deploy/docker` 目录执行以下命令，按需选择 `host`、`relay` 或两个服务。

```bash
docker compose -f compose.yaml -f compose.build.yaml up -d --build --wait host
```

默认监听 `127.0.0.1:8910`（主机）和 `127.0.0.1:8920`（中继）。容器使用 Linux host 网络，Caddy 可以沿用这两个回环地址，局域网主机也能识别真实网卡。两个容器以普通用户运行。Host 网络会让容器里的程序访问宿主机上对回环地址开放的服务，适合自用或可信用户部署。

```bash
docker compose ps
docker compose logs --tail 100 host
curl -fsS http://127.0.0.1:8910/health
curl -fsS http://127.0.0.1:8920/health
```

## 主机安装 Agent 并配对

在容器内安装所需的 Agent。镜像内有 Node.js、npm 和 Git。主机启动时会扫描 Agent，安装完成后也可以手动刷新。

| Agent | 安装 | 登录或配置 |
| --- | --- | --- |
| Codex | `docker compose exec host npm install -g @openai/codex` | `docker compose exec host codex login --device-auth` |
| OpenCode 1.x | `docker compose exec host npm install -g 'opencode-ai@^1'` | `docker compose exec host opencode auth login` |
| Claude Code | `docker compose exec host npm install -g @anthropic-ai/claude-code` | `docker compose exec host claude auth login` |

Agent 的安装目录、账号和配置保存在主机容器的 `/home/node` 卷中。默认工作区是 `/workspace`，也可以将 `REMOTEAI_DOCKER_WORKSPACE` 设为服务器上的项目绝对路径。挂载目录需允许容器用户（UID/GID 1000）读写，建议只挂载所需项目。

```bash
docker compose exec host ras-host-admin refresh
docker compose exec host ras-host-admin invite
```

客户端填写返回的 `invite` 和访问地址。地址按下方选用局域网、直连 WSS 或中继。首次配对在主机命令行批准，邀请的有效时间为 5 分钟。

```bash
docker compose exec host ras-host-admin status
docker compose exec host ras-host-admin approve '<待审批设备 ID>'
```

`ras-host-admin reject ID` 可以拒绝申请，`ras-host-admin revoke ID` 可以撤销已配对的设备。

## 选择访问方式

### 局域网直连

在可信局域网设置 `REMOTEAI_HOST_BIND_ADDRESS=0.0.0.0`，重建主机容器。防火墙只允许可信网段访问 8910。Android 客户端连接 `ws://<Ubuntu 局域网 IP>:8910/ws`。通过 HTTPS 打开的 Web 客户端优先使用下面的 WSS 方式，避免浏览器拦截混合内容。

### 公网直连 WSS

将主机域名指向运行 Caddy 的 Ubuntu 服务器，在 `.env` 加入以下配置并重建主机容器。

```dotenv
REMOTEAI_HOST_PUBLIC_URL=wss://host.example.com/ws
REMOTEAI_HOST_ALLOWED_ORIGIN=https://ras.xiaoshijourney.com
```

其中 `REMOTEAI_HOST_ALLOWED_ORIGIN` 填实际 Web 客户端的来源。例如 `https://ras.xiaoshijourney.com/app/` 对应 `https://ras.xiaoshijourney.com`。

把下面的域名块加入服务器现有的 Caddyfile。Caddy 只代理 WebSocket 和健康检查。

```caddyfile
host.example.com {
	@host_api path /ws /health
	handle @host_api {
		reverse_proxy 127.0.0.1:8910
	}
	handle {
		respond "not found" 404
	}
}
```

### 公网中继 WSS

已有中继域名继续使用 [Ubuntu 部署手册](https://github.com/xiaoshijourney/RemoteAISync/blob/main/deploy/ubuntu/README.md) 中的 Caddy 配置，新域名用相同配置代理 `/relay`、`/register-host` 和 `/health` 到 `127.0.0.1:8920`。注册和配对流程与原生 Ubuntu 中继一致。

```bash
docker compose exec relay sh -c 'exec remotaisync --mode relay --port "$REMOTEAI_RELAY_PORT" --issue-registration-code'
```

Windows 主机可用返回的注册邀请码建立房间。如果主机也用 Docker 部署，可以在中继服务器上把首次注册返回的房间号和令牌保存到权限为 600 的文件。

```bash
read -rsp '注册邀请码: ' registration_code
printf '\n'
(
  umask 077
  printf '{"registrationCode":"%s"}\n' "$registration_code" |
    curl -fsS -H 'Content-Type: application/json' --data-binary @- \
      https://relay.example.com/register-host > relay-room.env.json
)
unset registration_code
```

把 `relay-room.env.json` 中的 `room` 和 `hostToken` 分别填入主机的 `.env` 中的 `REMOTEAI_RELAY_ROOM` 和 `REMOTEAI_RELAY_HOST_TOKEN`，并将 `REMOTEAI_RELAY_URL` 设为 `wss://relay.example.com/relay`。重建主机容器后，客户端填写同一个中继地址、房间号、`clientToken` 和主机的一次性配对邀请。

## 更新与迁移

有新版本时，在同一目录替换 `compose.yaml`，保留现有 `.env`。使用原来的服务名运行 `docker compose up -d --pull always --wait host` 或 `docker compose up -d --pull always --wait relay`。如果 `.env` 设置了 `REMOTEAI_DOCKER_IMAGE`，先将其改为目标版本。仅修改运行配置时，执行对应服务的 `docker compose up -d --wait` 命令即可。

重建容器会保留工作区、配对记录、Agent 配置以及中继房间。维护时使用 `docker compose stop` 或 `docker compose down` 保留数据卷。删除数据卷会删除其中的状态。

从 systemd 迁移中继时，先在不同端口验证容器，然后安排切换。切换时停止旧的中继进程，将旧数据目录里的 `.remoteaisync/relay-rooms.json` 复制到容器的 `/relay-data/.remoteaisync/`，由 UID/GID 1000 持有，再按原来的两个密钥和端口启动容器。Caddy 可以继续使用原有后端地址。
