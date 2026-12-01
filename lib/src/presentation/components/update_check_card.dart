import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../application/client_update_checker.dart';
import '../../application/reload_client.dart';
import '../shad_theme.dart';

class UpdateCheckCard extends StatefulWidget {
  const UpdateCheckCard({
    required this.product,
    required this.target,
    required this.currentVersion,
    this.currentBuild = '1',
    super.key,
  });

  final String product;
  final String target;
  final String currentVersion;
  final String currentBuild;

  @override
  State<UpdateCheckCard> createState() => _UpdateCheckCardState();
}

class _UpdateCheckCardState extends State<UpdateCheckCard> {
  static const _installer = MethodChannel('com.remotaisync/app-update');
  late final _shared = widget.product == 'client';
  late final _checker = _shared
      ? ClientUpdateChecker.instance
      : ClientUpdateChecker(
          product: widget.product,
          target: widget.target,
          version: widget.currentVersion,
          build: int.parse(widget.currentBuild),
        );
  bool _installing = false;
  String? _message;

  @override
  void dispose() {
    if (!_shared) _checker.dispose();
    super.dispose();
  }

  Future<void> _install() async {
    final release = _checker.release;
    if (release == null || _installing) return;
    if (widget.target == 'web') {
      reloadClient();
      return;
    }
    final uri = release.downloadUrl;
    if (uri == null) return;
    setState(() {
      _installing = true;
      _message = null;
    });
    try {
      if (widget.target == 'android') {
        final status = await _installer.invokeMethod<String>('install', {
          'url': uri.toString(),
          'sha256': release.sha256,
          'size': release.size,
          'build': release.build,
        });
        if (mounted && status == 'permission_required') {
          setState(() => _message = '允许 RAS 安装应用后，返回再点一次「安装更新」。');
        }
      } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw StateError('Download unavailable');
      }
    } catch (_) {
      if (mounted) setState(() => _message = '更新未能开始，请重新检查并重试。');
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ShadTheme.of(context);
    return ListenableBuilder(
      listenable: _checker,
      builder: (context, _) {
        final release = _checker.hasUpdate ? _checker.release : null;
        final notes = _checker.installedNotes;
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.card,
            borderRadius: BorderRadius.circular(clientCornerRadius(context, 8)),
            border: Border.all(color: theme.colorScheme.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('软件更新', style: theme.textTheme.h4),
              const SizedBox(height: 6),
              Text('当前版本 ${_checker.version}+${_checker.build}'),
              Text(
                notes.isEmpty ? '暂无此版本的更新日志' : notes,
                style: theme.textTheme.muted,
              ),
              if (release != null) ...[
                const SizedBox(height: 12),
                const ShadSeparator.horizontal(),
                const SizedBox(height: 10),
                Text('发现新版本 ${release.label}'),
                if (release.notes.isNotEmpty)
                  Text(release.notes, style: theme.textTheme.muted),
                if (widget.target == 'android')
                  Text(
                    '安装包会在应用内下载并校验，再由 Android 系统确认覆盖安装。覆盖安装会保留连接配置，请勿先卸载旧版。',
                    style: theme.textTheme.muted,
                  ),
              ],
              if (_message != null || _checker.error != null) ...[
                const SizedBox(height: 8),
                Text(_message ?? _checker.error!, style: theme.textTheme.muted),
              ] else if (_checker.didCheck &&
                  !_checker.checking &&
                  release == null) ...[
                const SizedBox(height: 8),
                Text('暂无更新', style: theme.textTheme.muted),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_checker.target.isNotEmpty)
                      ShadButton.outline(
                        onPressed: _checker.checking || _installing
                            ? null
                            : _checker.check,
                        child: Text(_checker.checking ? '正在检查…' : '检查更新'),
                      ),
                    if (release != null &&
                        (widget.target == 'web' || release.downloadUrl != null))
                      ShadButton(
                        onPressed: _installing ? null : _install,
                        leading: const Icon(LucideIcons.download, size: 15),
                        child: Text(
                          _installing
                              ? '正在下载并验证…'
                              : switch (widget.target) {
                                  'web' => '刷新到新版',
                                  'android' => '安装更新',
                                  _ => '下载新版',
                                },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
