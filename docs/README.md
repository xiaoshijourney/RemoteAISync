# RemoteAISync 文档导航

这里按使用场景整理项目文档。首页只保留产品概览和入口，部署命令、协议细节与实验性设计放在对应专题中。

## 先选一个入口

| 你想做什么 | 推荐文档 |
| --- | --- |
| 查看产品介绍和最新界面 | [项目官网](https://ras.xiaoshijourney.com/) · [界面导览](界面导览.md) |
| 直接体验浏览器客户端（无需安装 App） | [RemoteAISync Web App](https://ras.xiaoshijourney.com/app/) |
| 从零启动手机/浏览器、Windows 主机和 Ubuntu 中继 | [全链路启动指南](全链路启动指南.md) |
| 判断应该直连还是使用三端中继 | [两端与三端部署指南](两端与三端部署指南.md) |
| 在 Ubuntu/VPS 部署 Host 或 Relay | [Ubuntu Relay and Host Deployment](../deploy/ubuntu/README.md) |

## 开发与协议

| 文档 | 内容 |
| --- | --- |
| [Host / Client Protocol](protocol.md) | WebSocket、Host/Client/Relay 角色、配对、消息和 Agent 接入边界 |
| [单窗口画面推流接口契约](screen-streaming.md) | 尚未实现的单窗口 WebRTC 推流设计边界和接口草案 |
| [RemoteAISync Brand Specification](../brand-spec.md) | Logo、颜色、字体、间距和产品文案基准 |
| 官网构建说明 | 当前官网发布源为本地 `.web/dist/`，部署时上传该目录内容 |
| [Beta 部署](beta-deployment.md) | 独立的体验客户端构建与部署 |

## 仓库结构

| 目录 | 内容 |
| --- | --- |
| `lib/`、`android/`、`web/`、`windows/` | 客户端、Windows 控制台及平台入口 |
| `host/` | 主机、中继和版本更新服务运行时 |
| `.web/site/` | 现行官网静态源文件，含已剪辑的公开视频；部署时使用 `.web/dist/` 的副本 |
| `release_portal/` | 版本发布管理网页 |
| `.web/dist/` | 当前产品官网静态发布产物 |
| `deploy/`、`tooling/` | 部署模板、打包与开发工具 |
| `docs/`、`assets/`、`test/` | 文档、运行素材和测试 |

本地发布包统一放在 `dist/releases/<版本>`。构建缓存、配对记录、运行日志和私有配置不进入 Git。

在 Windows 上用 PowerShell 把当前官网构建目录打成 ZIP：

```powershell
 .\tooling\package_release_zip.ps1 -SourceDirectory .\.web\dist -DestinationPath .\dist\RemoteAISync-Website.zip
```

脚本将文件直接放在 ZIP 根目录，生成的压缩包可用 Windows 资源管理器解压。

## 当前支持的 Agent

| Agent | 当前接入方式 | 关键边界 |
| --- | --- | --- |
| OpenCode | 本机 OpenCode Server API 与事件流 | 主机上的 OpenCode 服务必须可用 |
| Codex | 官方 CLI / app-server JSON-RPC | RemoteAISync 创建的会话可直接控制；已有桌面会话可读历史与排队发送。可选审批 Hook 处理符合条件的新请求，不会接管其他进程已挂起的原生请求 |
| Claude Code | 本地 CLI 与 JSONL 会话记录 | RemoteAISync 启动的任务可继续和停止；原生 Remote Control 与审批交接尚未集成 |

详细协议、会话归属和审批 Hook 限制见 [Host / Client Protocol](protocol.md)。状态页中的“可用”说明本机接入路径可用，不代表对应桌面程序已启动。

## 文档约定

- 公网连接使用 `wss://`；普通 `ws://` 仅用于可信局域网或 VPN。
- 文档中的 `host.example.com`、`relay.example.com` 等域名是示例，部署时替换为自己控制的域名。
- 不要提交真实密码、私钥、二维码、令牌、`.env` 文件或含凭据的截图。
- 当前版本没有端到端加密（E2EE）；TLS 终止代理和能够访问 Relay 主机/代理的人可能读取经过转发的应用消息。
