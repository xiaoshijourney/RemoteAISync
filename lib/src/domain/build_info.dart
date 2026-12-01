class RasBuildInfo {
  const RasBuildInfo._();

  static const version = String.fromEnvironment(
    'RAS_VERSION',
    defaultValue: '1.0.10',
  );
  static const build = int.fromEnvironment('RAS_BUILD', defaultValue: 25);
  static const label = '$version+$build';
  static const _configuredNotes = String.fromEnvironment('RAS_RELEASE_NOTES');
  static const releaseNotes = _configuredNotes != ''
      ? _configuredNotes
      : label == '1.0.10+25'
      ? '启动及每 24 小时检查更新，并显示当前版本日志。Android 支持应用内下载并发起覆盖安装（需系统确认，覆盖安装保留本地连接配置）。Windows 控制台可在启动时运行已保存的主机或中继服务配置。'
      : '';
}
