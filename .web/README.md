# RemoteAISync 官网 / Website

`site/` 是官网静态源码，包含页面、样式、脚本和公开展示素材。原始录屏、视频工程和未处理截图保留在本机，不属于官网部署目录。

发布时将 `site/` 的内容复制到空的 `.web/dist/`，再用 `tooling/package_release_zip.ps1` 打包；部署时只替换网站根目录的官网文件。`/app/`、`/app/beta/` 和 `/manage/` 各自使用独立的构建。

`site/` contains the static homepage source and public media. To publish it, copy its contents to an empty `.web/dist/` folder and package that directory with `tooling/package_release_zip.ps1`. The `/app/`, `/app/beta/`, and `/manage/` routes are built and deployed independently.
