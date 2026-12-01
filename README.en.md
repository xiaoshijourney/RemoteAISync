<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/branding/remoteaisync_icon_selected_transparent.svg">
    <img src="docs/assets/remoteaisync-logo.svg" width="96" alt="RemoteAISync logo">
  </picture>
  <h1>RemoteAISync</h1>
  <p><strong>Your agents stay on your computer. Pick up from your phone or browser.</strong></p>
  <p>Keep agents and project files on your own host. Review sessions and manage files with the Android client, or open the Web client without installing an app.</p>
</div>

<p align="center">
  <a href="https://ras.xiaoshijourney.com/"><img src="https://img.shields.io/badge/Website-ras.xiaoshijourney.com-202124?style=for-the-badge&logo=googlechrome&logoColor=white" alt="Project website"></a>
  <a href="https://ras.xiaoshijourney.com/app/"><img src="https://img.shields.io/badge/Open-Web_App-5B625D?style=for-the-badge&logo=googlechrome&logoColor=white" alt="Open Web App"></a>
  <a href="https://github.com/xiaoshijourney/RemoteAISync"><img src="https://img.shields.io/badge/GitHub-Source-17181D?style=for-the-badge&logo=github&logoColor=white" alt="GitHub source"></a>
  <a href="https://github.com/xiaoshijourney/RemoteAISync/issues"><img src="https://img.shields.io/badge/Feedback-Issues-6B716D?style=for-the-badge&logo=github" alt="Report an issue"></a>
</p>

**简体中文：** [README.md](README.md) · **Documentation:** [docs/README.md](docs/README.md) · **UI tour:** [界面导览](docs/界面导览.md) (Chinese)

## Product Preview

### Windows host console

Check service and Agent status, switch between Host and Relay modes, and manage connection information and settings from one console.

<img src="docs/assets/desktop-host-overview.png" width="100%" alt="Updated Windows host console; pairing information redacted">

### Works in your phone's browser

These real captures show the **Web client in a mobile browser**. Open the [Web client](https://ras.xiaoshijourney.com/app/) and pair it with your own host. Installing an app is optional; the Android client is also available.

| Sessions | Files | Connections |
| :---: | :---: | :---: |
| <img src="docs/assets/phone/ras-home.png" width="260" alt="Mobile Web session page"> | <img src="docs/assets/phone/ras-files.png" width="260" alt="Mobile Web file manager"> | <img src="docs/assets/phone/ras-connection.png" width="260" alt="Mobile Web host pairing and connection page; identifiers redacted"> |
| Read replies and tool activity; send messages and attachments. | Browse, download, delete, view, and edit files. | Add or switch hosts; pair by QR code or manual entry. |

[Explore the interface and controls →](docs/界面导览.md) (Chinese)

## One host, flexible connections

RemoteAISync consists of a client, an Agent host, and an optional self-hosted Relay. Agents run on your Windows or Linux host. Clients connect directly over a local network, through public WSS, or via a Relay you operate. The project does not provide model hosting or proxy model-provider accounts.

```mermaid
flowchart LR
  Client[Android / Web client] -->|LAN WS or public WSS| Host[RemoteAISync host]
  Host --> Agent[OpenCode / Codex / Claude Code]
  Client -->|Optional public WSS| Relay[Self-hosted Relay]
  Relay --> Host
  Host --> Files[Host workspace files]
```

### Supported Agents

<p>
  <img src="docs/assets/agents/opencode.svg" width="48" alt="OpenCode logo"> <strong>OpenCode</strong>
  &nbsp;&nbsp;&nbsp;
  <img src="docs/assets/agents/codex.svg" width="48" alt="Codex logo"> <strong>Codex</strong>
  &nbsp;&nbsp;&nbsp;
  <img src="docs/assets/agents/claude.svg" width="48" alt="Claude Code logo"> <strong>Claude Code</strong>
</p>

Integration and available controls differ by Agent. For example, RemoteAISync cannot take over an active turn owned by the Codex desktop app. See the Agent notes in the [documentation index](docs/README.md).

## What you can do

- **Remote sessions:** Review and continue supported Agent sessions, create sessions, send messages, and inspect replies and tool activity. Available controls depend on the Agent and session type.
- **Workspace files:** Browse host directories, view and edit text files, upload attachments, download files, and delete selected files.
- **Trusted pairing:** Pair with a single-use invitation from the host. First-time connections require host approval; paired devices can be reviewed and revoked.
- **Flexible routes:** Connect directly over LAN, connect to a public host over WSS, or use a self-hosted Relay for both phone and host.
- **Host and Relay:** Manage the host through the Windows desktop UI, or run headless Host and Relay services on Ubuntu/Linux.

## Get started

| Goal | Guide |
| --- | --- |
| Try the client in a browser | [Open the RemoteAISync Web App](https://ras.xiaoshijourney.com/app/) |
| Start the client, host, and relay end to end | [Full startup guide](docs/全链路启动指南.md) |
| Choose direct or three-part deployment | [Two-part and three-part deployment guide](docs/两端与三端部署指南.md) |
| Deploy a Host or Relay on Ubuntu | [Ubuntu deployment manual (English)](deploy/ubuntu/README.md) |
| Run a Host or Relay with Docker | [Docker Compose deployment guide](deploy/docker/README.md) |
| Find other project docs | [Documentation index](docs/README.md) |

## Security boundary

Use WSS for public connections; plain `ws://` is for trusted LAN or VPN networks only. **The current version does not provide end-to-end encryption (E2EE).** A TLS-terminating proxy and operators with access to a Relay host or proxy may be able to read application messages passing through them. Relay forwards connections; it does not run Agents. Pair only trusted devices and protect host, relay, and device credentials.

## Project links

- [Website](https://ras.xiaoshijourney.com/) · [Web App](https://ras.xiaoshijourney.com/app/) · [GitHub](https://github.com/xiaoshijourney/RemoteAISync)
- [Issues and suggestions](https://github.com/xiaoshijourney/RemoteAISync/issues)
- [MIT License](LICENSE)
