# RemoteAISync Beta 体验服部署

Beta 是独立构建的 Web 客户端，入口为 `https://ras.xiaoshijourney.com/app/beta/`。页面默认打开会话页，显示体验提示并在后台自动连接专用 Windows Host。Beta 复用 RemoteAISync 的 `client.hello` 握手与 WSS 传输；Host 通过固定访问密钥允许重复连接，不需要普通的一次性配对邀请或逐个审批。

## 体验边界

- 所有访客共享 Host 管理员指定的工作目录和 Agent 环境；会话列表按浏览器设备凭据隔离，文件内容和对工作区的改动仍然是共享的。
- Agent 会收到工作区规则。Claude Code 通过独立的系统参数接收这条规则；发给客户端的会话记录也会移除旧版插入的规则。提示词不能限制 Agent CLI 的操作系统权限。公开部署前，使用专用隔离环境，确认其系统权限和挂载范围不会暴露主机的其他目录。
- 固定密钥编译进公开网页，任何访客都能从浏览器代码或请求中提取它。它只用于开启 Beta Host 入口，不是秘密，也不能识别个人。不要把普通配对令牌、中继管理密钥或注册码用作 Beta 密钥。
- 不增加 Beta 专属的访客人数、会话时长、上传大小或封禁策略。现有 Host、Agent 和上传功能自身的限制仍然适用。管理员可以关闭 Beta 或轮换密钥；这会影响所有访客。
- WSS 必须由 Host 端的 TLS 入口提供。Agent 仍以运行 Host 的 Windows 账户权限执行，因此应使用专用体验机和专用 Windows 账户，不要在该账户中放个人文件、密钥或日常登录凭据。

## Host 配置

1. 在 Host 设置中将允许访问的根文件夹设为 `C:\RAS\RAS_SESSION`，并启用“限制在指定文件夹内”。Beta 连接后由 Host 将此目录作为默认工作目录；文件浏览、读写、上传目标和工作目录切换均受 Host 范围检查。这项设置不是 Windows 沙箱。
2. 开启公网主机 WSS，使用 `wss://rasbeta.xiaoshijourney.com/ws`，并将浏览器来源设为 `https://ras.xiaoshijourney.com`。
3. 开启 Beta 固定访问，设置至少 32 个字符的固定密钥。
4. 点击“应用并启动”或“保存并重启”。确认 Host 状态正常，并能从公网 WSS 地址连通。

Host 只有在固定密钥有效、共享工作目录已选择且文件访问范围已启用时才会启动公开 Beta。Beta 页面不会自行指定服务器文件路径，而是使用 Host 在握手状态中提供的受限工作目录。普通客户端配对流程保持原状。

## 构建 Beta Web

在仓库根目录执行。地址和密钥只从环境变量读取，脚本会在缺少配置时停止；不要把真实密钥提交到仓库。

```bash
export RAS_BETA_HOST_URL='wss://rasbeta.xiaoshijourney.com/ws'
export RAS_BETA_ACCESS_KEY='替换为与 Host 相同的 32 位以上密钥'
bash deploy/ubuntu/build_beta_web.sh
```

默认产物位于 `dist/web/app/beta/`，构建使用 `/app/beta/` 作为资源基路径，正式版 `/app/` 不会被改写。可传入不同的输出目录：

```bash
bash deploy/ubuntu/build_beta_web.sh /tmp/ras-beta/app/beta
```

部署时将生成目录内容同步到网站根目录下的 `app/beta/`，例如 `/var/www/ras.xiaoshijourney.com/app/beta/`。现有 Caddy `/app/*` 静态站点回退会处理此路由，无需新增公网 API 或打开 Host 管理端口。

## 验证

- 页面地址为 `/app/beta/`，刷新后仍加载 Beta 构建。
- 会话页自动连接；连接失败时可以从连接页重试。不需要二维码或主机逐个审批。
- Host 的已连接客户端中能区分 Beta 设备名，Beta Web 的会话列表只显示该浏览器设备创建的会话。
- Beta 用户只能通过 RemoteAISync 文件接口访问选定的共享目录；工作区内的 `.remoteaisync` 内部数据目录会隐藏并拒绝读取。
- 普通版 `/app/` 仍使用普通配对邀请，正式客户端不会携带 Beta 构建密钥。
