<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/remoteaisync_icon_selected_transparent.svg">
    <img src="docs/assets/remoteaisync-logo.svg" width="96" alt="RemoteAISync Logo">
  </picture>
  <h1>RemoteAISync</h1>
  <p><strong>Agent 留在电脑上，手机和浏览器随时接手。</strong></p>
  <p>远程查看会话、发送消息、管理项目文件。<br>使用 Android 客户端，或直接打开 Web 客户端，无需安装 App。</p>
</div>

<p align="center">
  <a href="https://ras.xiaoshijourney.com/"><img src="https://img.shields.io/badge/项目官网-ras.xiaoshijourney.com-17181D?style=for-the-badge" alt="项目官网"></a>
  <a href="https://ras.xiaoshijourney.com/app/"><img src="https://img.shields.io/badge/打开-Web_客户端-5B625D?style=for-the-badge&logo=googlechrome&logoColor=white" alt="打开 Web 客户端"></a>
  <a href="https://github.com/xiaoshijourney/RemoteAISync/releases"><img src="https://img.shields.io/badge/下载-Releases-303038?style=for-the-badge&logo=github&logoColor=white" alt="查看发布版本"></a>
</p>

<p align="center">
  <a href="README.en.md">English</a> ·
  <a href="docs/界面导览.md">界面导览</a> ·
  <a href="docs/README.md">文档导航</a> ·
  <a href="https://github.com/xiaoshijourney/RemoteAISync/issues">问题反馈</a>
</p>

## 一套客户端，连接自己的 Agent

RemoteAISync 连接你自己的 Agent 主机。Agent 与项目文件保留在 Windows 或 Linux 电脑上，手机与浏览器提供远程操作入口。项目不提供模型云服务，也不代理模型供应商账户。

| <img src="docs/assets/agents/opencode.svg" width="56" alt="OpenCode Logo"><br>OpenCode | <img src="docs/assets/agents/codex.svg" width="56" alt="Codex Logo"><br>Codex | <img src="docs/assets/agents/claude.svg" width="56" alt="Claude Code Logo"><br>Claude Code |
| :---: | :---: | :---: |
| 通过本机 Server API 接入 | 通过官方 CLI / app-server 接入 | 通过本机 CLI 与 JSONL 记录接入 |

各 Agent 的可用操作和会话控制边界不同，详见[接入方式与边界](docs/README.md#当前支持的-agent)。

## 看得见的主机，随手可用的客户端

### Windows 主机控制台

查看服务运行状态与 Agent 接入情况，在同一个控制台切换主机和中继模式，并管理连接信息与设置。

<img src="docs/assets/desktop-host-overview.png" width="100%" alt="新版 Windows 主机控制台：服务控制、Agent 适配状态和日志；配对信息已遮盖">

### 手机浏览器也能用

下面三张实机截图来自手机浏览器中的 **Web 客户端**。打开 [Web 入口](https://ras.xiaoshijourney.com/app/)，连接并配对自己的主机即可使用；不必先安装 App。Android 客户端同样保留。

| 会话 | 文件 | 连接 |
| :---: | :---: | :---: |
| <img src="docs/assets/phone/ras-home.png" width="260" alt="手机 Web 客户端会话页：消息、代码块和输入工具"> | <img src="docs/assets/phone/ras-files.png" width="260" alt="手机 Web 客户端文件页：目录浏览、搜索和工作目录选择"> | <img src="docs/assets/phone/ras-connection.png" width="260" alt="手机 Web 客户端连接页：主机管理、配对和中继设置，标识信息已遮盖"> |
| 查看回复与工具活动，发送消息和附件。 | 浏览、下载、删除文件，查看与编辑文本。 | 添加与切换主机，扫码或手动配对。 |

[查看更多界面与操作说明 →](docs/界面导览.md)

## 从连接到处理任务

| 能力 | 你可以做什么 |
| --- | --- |
| **远程会话** | 切换 Agent、选择历史会话或创建会话，发送消息、查看回复与工具活动；控制项随 Agent 和会话类型变化。 |
| **工作区文件** | 浏览与搜索主机目录、创建文件夹、选择会话工作目录、查看和编辑文本，以及上传、下载和删除文件。 |
| **主机配对** | 扫码或手动输入主机邀请；首次连接由主机批准，已配对设备可在主机端查看和撤销。 |
| **连接路线** | 同一局域网直连、公网主机 WSS 直连，或通过自己部署的 Relay 中继访问。 |
| **服务管理** | Windows 提供桌面控制台；Ubuntu/Linux 可运行无头 Host 或 Relay。Relay 转发连接，Agent 始终在主机运行。 |

## 选择你的连接方式


```mermaid
flowchart LR
  Client[Android / Web 客户端] -->|局域网 WS / 公网 WSS| Host[自己的 Agent 主机]
  Client -->|WSS，可选| Relay[自托管 Relay]
  Relay --> Host
  Host --> Agent[OpenCode / Codex / Claude Code]
  Host --> Files[项目与文件]
```

部署命令、反向代理和配对步骤集中在独立文档中：

| 你的目标 | 入口 |
| --- | --- |
| 直接使用浏览器客户端 | [打开 Web 客户端](https://ras.xiaoshijourney.com/app/) |
| 了解新版主机和客户端界面 | [界面导览](docs/界面导览.md) |
| 从零启动客户端、主机和中继 | [全链路启动指南](docs/全链路启动指南.md) |
| 选择直连或自托管中继 | [两端与三端部署指南](docs/两端与三端部署指南.md) |
| 在 Ubuntu 部署 Host / Relay | [Ubuntu 部署手册（英文）](deploy/ubuntu/README.md) |
| 在 Ubuntu 使用 Docker 部署 | [Docker Compose 部署手册](deploy/docker/README.md) |
| 查找协议、Agent 边界和其他文档 | [文档导航](docs/README.md) |

## 安全边界

公网连接使用 **WSS**；普通 WS 仅用于可信局域网或 VPN。当前版本**不提供端到端加密（E2EE）**：TLS 终止代理以及能够访问 Relay 主机或代理的运营者，可能读取经其转发的应用消息。请只配对可信设备，并妥善保管主机、中继和设备凭据。

## 参与项目

欢迎通过 [Issues](https://github.com/xiaoshijourney/RemoteAISync/issues) 提交问题和建议，或通过 Pull Request 参与改进。反馈时请说明客户端、主机、Agent 类型与复现步骤，并遮盖截图中的凭据和配对信息。

[项目官网](https://ras.xiaoshijourney.com/) · [发布版本](https://github.com/xiaoshijourney/RemoteAISync/releases) · [MIT License](LICENSE)
