import 'package:flutter/material.dart';

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../../domain/models.dart';
import 'agent_brand_mark.dart';
import 'rounded_text_field.dart';
import '../shad_theme.dart';

class AgentMessageScroller extends StatefulWidget {
  const AgentMessageScroller({
    required this.children,
    required this.messageCount,
    this.sessionKey,
    this.hasOlderMessages = false,
    this.loadingOlderMessages = false,
    this.onLoadOlderMessages,
    super.key,
  });

  final List<Widget> children;
  final int messageCount;
  final String? sessionKey;
  final bool hasOlderMessages;
  final bool loadingOlderMessages;
  final Future<void> Function()? onLoadOlderMessages;

  @override
  State<AgentMessageScroller> createState() => _AgentMessageScrollerState();
}

class _AgentMessageScrollerState extends State<AgentMessageScroller> {
  final _scrollController = ScrollController();
  bool _pinnedToBottom = true;
  bool _atHistoryTop = false;
  bool _requestingOlderMessages = false;
  bool _pendingHistoryAnchorCorrection = false;
  int _messageCountBeforeHistoryLoad = 0;
  double _pixelsBeforeHistoryLoad = 0;
  double _extentBeforeHistoryLoad = 0;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updatePinnedState);
    if (widget.sessionKey != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
  }

  @override
  void didUpdateWidget(covariant AgentMessageScroller oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sessionKey != oldWidget.sessionKey) {
      _pendingHistoryAnchorCorrection = false;
      _requestingOlderMessages = false;
      _atHistoryTop = false;
      if (widget.sessionKey != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
      }
      return;
    }
    if (widget.messageCount > oldWidget.messageCount &&
        _pendingHistoryAnchorCorrection) {
      _pendingHistoryAnchorCorrection = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final position = _scrollController.position;
        final addedExtent = position.maxScrollExtent - _extentBeforeHistoryLoad;
        final target = (_pixelsBeforeHistoryLoad + addedExtent)
            .clamp(0.0, position.maxScrollExtent)
            .toDouble();
        position.jumpTo(target);
        _pinnedToBottom = false;
        _setAtHistoryTop(target <= 44);
      });
    } else if (widget.messageCount > oldWidget.messageCount &&
        _pinnedToBottom) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToBottom(animate: true);
      });
    }
  }

  void _scrollToBottom({bool animate = false}) {
    if (!_scrollController.hasClients) return;
    final target = _scrollController.position.maxScrollExtent;
    if (animate) {
      _scrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
      );
    } else {
      _scrollController.jumpTo(target);
    }
    _pinnedToBottom = true;
  }

  void _updatePinnedState() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    _pinnedToBottom = position.maxScrollExtent - position.pixels < 88;
    final atTop = position.pixels <= 44;
    _setAtHistoryTop(atTop);
    if (position.maxScrollExtent > 32 &&
        position.pixels <= 56 &&
        widget.hasOlderMessages &&
        !widget.loadingOlderMessages &&
        !_requestingOlderMessages &&
        widget.onLoadOlderMessages != null) {
      unawaited(_loadOlderMessages());
    }
  }

  void _setAtHistoryTop(bool value) {
    if (_atHistoryTop == value || !mounted) return;
    setState(() => _atHistoryTop = value);
  }

  Future<void> _loadOlderMessages() async {
    if (_requestingOlderMessages ||
        !widget.hasOlderMessages ||
        widget.onLoadOlderMessages == null ||
        !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    _pixelsBeforeHistoryLoad = position.pixels;
    _extentBeforeHistoryLoad = position.maxScrollExtent;
    _messageCountBeforeHistoryLoad = widget.messageCount;
    _pendingHistoryAnchorCorrection = true;
    setState(() => _requestingOlderMessages = true);
    try {
      await widget.onLoadOlderMessages!();
    } catch (_) {
      // The next deliberate scroll to the top can retry a transient failure.
    } finally {
      if (mounted) {
        setState(() => _requestingOlderMessages = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_pendingHistoryAnchorCorrection &&
              widget.messageCount == _messageCountBeforeHistoryLoad) {
            _pendingHistoryAnchorCorrection = false;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_updatePinnedState)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final itemIndexByKey = <Key, int>{};
    for (var index = 0; index < widget.children.length; index++) {
      final key = widget.children[index].key;
      if (key != null) itemIndexByKey[key] = index;
    }
    final showHistoryStatus =
        _atHistoryTop &&
        (widget.loadingOlderMessages ||
            _requestingOlderMessages ||
            !widget.hasOlderMessages);
    // Keep message repainting isolated from the composer and navigation. This
    // matters on mobile where keyboard insets can rebuild the parent column.
    return RepaintBoundary(
      child: Stack(
        children: [
          ListView.builder(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
            itemCount: widget.children.length,
            findChildIndexCallback: (key) => itemIndexByKey[key],
            itemBuilder: (context, index) => widget.children[index],
          ),
          if (showHistoryStatus)
            Positioned(
              top: 7,
              left: 0,
              right: 0,
              child: IgnorePointer(
                child: Center(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: shadSurface.withValues(alpha: .96),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: shadLine),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        widget.loadingOlderMessages || _requestingOlderMessages
                            ? '正在加载更早的消息…'
                            : '已到最早的历史消息',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AgentMessageMarker extends StatelessWidget {
  const AgentMessageMarker({
    required this.label,
    required this.time,
    required this.icon,
    this.color = shadMuted,
    super.key,
  });

  final String label;
  final String time;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: color),
        const SizedBox(width: 6),
        Flexible(fit: FlexFit.loose, child: text),
        const SizedBox(width: 7),
        Text(time, maxLines: 1, style: style),
      ],
    );
  }
}

class AgentThinkingMarker extends StatefulWidget {
  const AgentThinkingMarker({super.key});

  @override
  State<AgentThinkingMarker> createState() => _AgentThinkingMarkerState();
}

class _AgentThinkingMarkerState extends State<AgentThinkingMarker>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimationWithAccessibility();
  }

  void _syncAnimationWithAccessibility() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
    } else if (!_animation.isAnimating) {
      _animation.repeat();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _animation,
        // Text and the icon never change. Keeping them as the child avoids
        // rebuilding and relaying out the label on every animation tick.
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.sparkles, size: 15, color: shadPrimary),
            SizedBox(width: 7),
            Text(
              'Agent 正在思考',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        builder: (context, child) {
          final progress = reducedMotion ? .5 : _animation.value;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              child!,
              const SizedBox(width: 8),
              SizedBox(
                width: 34,
                height: 4,
                child: CustomPaint(
                  painter: _ThinkingIndicatorPainter(progress),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ThinkingIndicatorPainter extends CustomPainter {
  const _ThinkingIndicatorPainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Paint()
      ..color = shadLine
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    final marker = Paint()
      ..color = shadPrimary
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    final y = size.height / 2;
    final start = size.width * .08;
    final end = size.width * .92;
    canvas.drawLine(Offset(start, y), Offset(end, y), track);
    final x = start + (end - start) * progress;
    canvas.drawLine(Offset(x - 4, y), Offset(x + 4, y), marker);
  }

  @override
  bool shouldRepaint(covariant _ThinkingIndicatorPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class AgentMessageTile extends StatelessWidget {
  const AgentMessageTile({
    required this.message,
    this.agentId = 'opencode',
    this.onOpenAttachment,
    this.attachmentPreviewBytes,
    this.assistantImageBytes,
    this.onOpenAssistantImage,
    super.key,
  });

  final AgentMessage message;
  final String agentId;
  final ValueChanged<AgentAttachment>? onOpenAttachment;
  final Future<Uint8List>? Function(AgentAttachment)? attachmentPreviewBytes;
  final Future<Uint8List?> Function(String path)? assistantImageBytes;
  final Future<void> Function(String path, String label)? onOpenAssistantImage;

  @override
  Widget build(BuildContext context) {
    if (message.author == MessageAuthor.system) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: ShadAlert(
          icon: const Icon(LucideIcons.circleCheck),
          title: const Text('系统事件'),
          description: Text(message.text),
        ),
      );
    }

    if (message.author == MessageAuthor.tool) {
      return AgentToolCallGroup(messages: [message]);
    }

    if (message.author == MessageAuthor.user) {
      return Padding(
        padding: const EdgeInsets.only(left: 34, bottom: 14),
        child: Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: shadMutedBackground,
                borderRadius: BorderRadius.circular(
                  clientCornerRadius(context, 12),
                ),
                border: Border.all(color: shadLine),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final attachment in message.attachments) ...[
                      AgentAttachmentCard(
                        attachment: attachment,
                        previewBytes: attachmentPreviewBytes?.call(attachment),
                        onPressed: onOpenAttachment == null
                            ? null
                            : () => onOpenAttachment!(attachment),
                      ),
                      const SizedBox(height: 8),
                    ],
                    if (message.text.isNotEmpty)
                      AgentRichMessage(text: message.text),
                    const SizedBox(height: 12),
                    AgentMessageMarker(
                      label: '你',
                      time: message.time,
                      icon: LucideIcons.userRound,
                      color: shadPrimary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AgentBrandMark(agentId: agentId, size: 28),
          const SizedBox(width: 9),
          Expanded(
            child: _CollapsibleMessageContent(
              key: ValueKey('assistant-${message.id}'),
              initiallyCollapsed: false,
              preview: message.text,
              toggleKey: Key('toggle-message-${message.id}'),
              header: AgentMessageMarker(
                label: 'Agent',
                time: message.time,
                icon: LucideIcons.sparkles,
                color: shadPrimary,
              ),
              content: AgentRichMessage(
                text: message.text,
                imageBytes: assistantImageBytes,
                onOpenImage: onOpenAssistantImage,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AgentToolCallGroup extends StatefulWidget {
  const AgentToolCallGroup({required this.messages, super.key});

  final List<AgentMessage> messages;

  @override
  State<AgentToolCallGroup> createState() => _AgentToolCallGroupState();
}

class AgentInternalProgressGroup extends StatefulWidget {
  const AgentInternalProgressGroup({required this.messages, super.key});

  final List<AgentMessage> messages;

  @override
  State<AgentInternalProgressGroup> createState() =>
      _AgentInternalProgressGroupState();
}

class _AgentInternalProgressGroupState
    extends State<AgentInternalProgressGroup> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final messages = widget.messages;
    final count = messages.length;
    final first = messages.first;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ShadCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShadButton.ghost(
              key: Key('toggle-internal-progress-${first.id}'),
              width: double.infinity,
              onPressed: () => setState(() => _expanded = !_expanded),
              leading: const Icon(LucideIcons.listTree, size: 16),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ShadBadge.secondary(child: Text('$count')),
                  const SizedBox(width: 6),
                  Icon(
                    _expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                    size: 16,
                  ),
                ],
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: AgentMessageMarker(
                  label: '内部进度 · $count 项',
                  time: first.time,
                  icon: LucideIcons.loaderCircle,
                ),
              ),
            ),
            AnimatedSize(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: _expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var index = 0; index < count; index++) ...[
                            if (messages[index].author == MessageAuthor.tool)
                              _InternalToolActivity(message: messages[index])
                            else
                              Text(
                                _stripProgressMarkers(messages[index].text),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            if (index < count - 1) const SizedBox(height: 7),
                          ],
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity, height: 0),
            ),
          ],
        ),
      ),
    );
  }
}

class _InternalToolActivity extends StatelessWidget {
  const _InternalToolActivity({required this.message});

  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final title = message.text.split('\n').first.trim();
    final detail = message.text.substring(title.length).trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(LucideIcons.terminal, size: 14, color: shadMuted),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                title.isEmpty ? '工具调用' : title,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ),
            Text(message.time, style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
        if (detail.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 20, top: 3),
            child: SelectableText(
              detail,
              maxLines: 6,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
            ),
          ),
      ],
    );
  }
}

String _stripProgressMarkers(String text) {
  final value = text.trim();
  if (value.startsWith('**') && value.endsWith('**') && value.length >= 4) {
    return value.substring(2, value.length - 2).trim();
  }
  return value;
}

class _AgentToolCallGroupState extends State<AgentToolCallGroup> {
  @override
  Widget build(BuildContext context) {
    final first = widget.messages.first;
    final count = widget.messages.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ShadCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: ShadAccordion<String>(
          children: [
            ShadAccordionItem<String>(
              key: Key('toggle-tool-group-${first.id}'),
              value: first.id,
              padding: const EdgeInsets.symmetric(vertical: 8),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              separator: const SizedBox.shrink(),
              title: Row(
                children: [
                  const Icon(LucideIcons.terminal, size: 16, color: shadMuted),
                  const SizedBox(width: 9),
                  Expanded(
                    child: AgentMessageMarker(
                      label: '执行轨迹 · $count 步',
                      time: first.time,
                      icon: LucideIcons.wrench,
                    ),
                  ),
                  ShadBadge.secondary(child: Text('$count 步')),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.only(top: 5, bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < count; index++) ...[
                      _TraceStep(
                        index: index,
                        count: count,
                        message: widget.messages[index],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TraceStep extends StatelessWidget {
  const _TraceStep({
    required this.index,
    required this.count,
    required this.message,
  });

  final int index;
  final int count;
  final AgentMessage message;

  @override
  Widget build(BuildContext context) {
    final lines = message.text.split('\n');
    final title = lines.first.trim().isEmpty ? '工具调用' : lines.first.trim();
    final detail = lines.length == 1 ? '' : lines.skip(1).join('\n').trim();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: index == count - 1 ? shadPrimary : shadMuted,
                  ),
                ),
                if (index < count - 1)
                  Expanded(child: Container(width: 1, color: shadLine)),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: index == count - 1 ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.labelLarge),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    SelectableText(
                      detail,
                      style: Theme.of(
                        context,
                      ).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CollapsibleMessageContent extends StatefulWidget {
  const _CollapsibleMessageContent({
    required this.header,
    required this.preview,
    required this.content,
    required this.initiallyCollapsed,
    required this.toggleKey,
    super.key,
  });

  final Widget header;
  final String preview;
  final Widget content;
  final bool initiallyCollapsed;
  final Key toggleKey;

  @override
  State<_CollapsibleMessageContent> createState() =>
      _CollapsibleMessageContentState();
}

class _CollapsibleMessageContentState
    extends State<_CollapsibleMessageContent> {
  late bool _collapsed = widget.initiallyCollapsed;

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview
        .replaceAll(RegExp(r'[*_`#>]'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: widget.header),
            Tooltip(
              message: _collapsed ? '展开内容' : '折叠内容',
              child: ShadIconButton.ghost(
                key: widget.toggleKey,
                onPressed: () => setState(() => _collapsed = !_collapsed),
                icon: Icon(
                  _collapsed ? LucideIcons.chevronDown : LucideIcons.chevronUp,
                  size: 16,
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.topLeft,
          child: _collapsed
              ? Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    preview,
                    maxLines: widget.initiallyCollapsed ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: widget.content,
                ),
        ),
      ],
    );
  }
}

class AgentRichMessage extends StatelessWidget {
  const AgentRichMessage({
    required this.text,
    this.imageBytes,
    this.onOpenImage,
    super.key,
  });

  final String text;
  final Future<Uint8List?> Function(String path)? imageBytes;
  final Future<void> Function(String path, String label)? onOpenImage;

  @override
  Widget build(BuildContext context) {
    final fence = RegExp(r'```([^\r\n`]*)\r?\n([\s\S]*?)```');
    final parts = <Widget>[];
    var cursor = 0;
    for (final match in fence.allMatches(text)) {
      final before = text.substring(cursor, match.start).trimRight();
      if (before.isNotEmpty) {
        parts.add(_richParagraph(context, before));
      }
      parts.add(
        AgentCodeBlock(
          code: match.group(2) ?? '',
          language: match.group(1)?.trim() ?? '',
        ),
      );
      cursor = match.end;
    }
    final remainder = text.substring(cursor).trim();
    if (remainder.isNotEmpty) parts.add(_richParagraph(context, remainder));
    if (parts.isEmpty) parts.add(_richParagraph(context, text));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < parts.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          parts[index],
        ],
      ],
    );
  }

  Widget _richParagraph(BuildContext context, String value) {
    final imagePattern = RegExp(r'!\[([^\]]*)\]\(([^)\r\n]+)\)');
    final matches = imagePattern.allMatches(value).toList(growable: false);
    if (matches.isEmpty) return _paragraph(context, value);
    final children = <Widget>[];
    var cursor = 0;
    for (final match in matches) {
      final before = value.substring(cursor, match.start);
      if (before.trim().isNotEmpty) children.add(_paragraph(context, before));
      final label = (match.group(1) ?? '').trim();
      final rawPath = (match.group(2) ?? '').trim();
      children.add(
        _AgentInlineImage(
          path: rawPath,
          label: label.isEmpty ? '图片' : label,
          imageBytes: imageBytes,
          onOpenImage: onOpenImage,
        ),
      );
      cursor = match.end;
    }
    final after = value.substring(cursor);
    if (after.trim().isNotEmpty) children.add(_paragraph(context, after));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          children[index],
        ],
      ],
    );
  }

  Widget _paragraph(BuildContext context, String value) {
    return SelectableText(value, style: Theme.of(context).textTheme.bodyMedium);
  }
}

class _AgentInlineImage extends StatelessWidget {
  const _AgentInlineImage({
    required this.path,
    required this.label,
    this.imageBytes,
    this.onOpenImage,
  });

  final String path;
  final String label;
  final Future<Uint8List?> Function(String path)? imageBytes;
  final Future<void> Function(String path, String label)? onOpenImage;

  @override
  Widget build(BuildContext context) {
    final isRemote = path.startsWith('http://') || path.startsWith('https://');
    if (isRemote) {
      return _imageButton(
        context,
        Image.network(
          path,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => _missingImage(context),
        ),
      );
    }
    if (imageBytes == null) return _missingImage(context);
    return FutureBuilder<Uint8List?>(
      future: imageBytes!(path),
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          return _imageButton(
            context,
            Image.memory(
              snapshot.data!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => _missingImage(context),
            ),
          );
        }
        if (snapshot.hasError) return _missingImage(context);
        return const SizedBox(
          width: 180,
          height: 110,
          child: Center(child: ShadProgress()),
        );
      },
    );
  }

  Widget _imageButton(BuildContext context, Widget image) {
    final child = ClipRRect(
      borderRadius: BorderRadius.circular(clientCornerRadius(context, 12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 210, maxHeight: 154),
        child: image,
      ),
    );
    return GestureDetector(
      key: ValueKey('assistant-image-$path'),
      onTap: onOpenImage == null ? null : () => onOpenImage!(path, label),
      child: ShadCard(padding: EdgeInsets.zero, child: child),
    );
  }

  Widget _missingImage(BuildContext context) => ShadCard(
    padding: const EdgeInsets.all(12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(LucideIcons.imageOff, size: 18, color: shadMuted),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            label.isEmpty ? '无法加载图片' : label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
}

class AgentCodeBlock extends StatelessWidget {
  const AgentCodeBlock({required this.code, this.language = '', super.key});

  final String code;
  final String language;

  Future<void> _copy(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!context.mounted) return;
    ShadToaster.of(context).show(const ShadToast(title: Text('代码已复制')));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: const Color(0xFF18181B),
        borderRadius: BorderRadius.circular(clientCornerRadius(context, 12)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(11, 5, 5, 5),
            child: Row(
              children: [
                Text(
                  language.isEmpty ? 'CODE' : language.toUpperCase(),
                  style: const TextStyle(
                    color: Color(0xFFA1A1AA),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Tooltip(
                  message: '复制代码',
                  child: ShadIconButton.ghost(
                    height: 28,
                    width: 28,
                    padding: EdgeInsets.zero,
                    foregroundColor: const Color(0xFFD4D4D8),
                    hoverForegroundColor: Colors.white,
                    onPressed: () => _copy(context),
                    icon: const Icon(LucideIcons.copy, size: 14),
                  ),
                ),
              ],
            ),
          ),
          const ShadSeparator.horizontal(color: Color(0xFF3F3F46)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(11),
            child: SelectableText(
              code.trimRight(),
              style: const TextStyle(
                color: Color(0xFFF4F4F5),
                fontFamily: 'monospace',
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AgentAttachmentCard extends StatelessWidget {
  const AgentAttachmentCard({
    required this.attachment,
    this.onPressed,
    this.previewBytes,
    super.key,
  });

  final AgentAttachment attachment;
  final VoidCallback? onPressed;
  final Future<Uint8List>? previewBytes;

  @override
  Widget build(BuildContext context) {
    final previewable = isAgentAttachmentPreviewable(attachment.name);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320, minWidth: 185),
      child: ShadCard(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onPressed,
          child: Row(
            children: [
              _AttachmentPreview(
                attachment: attachment,
                previewBytes: previewBytes,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      attachment.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    Text(
                      '${formatAttachmentSize(attachment.sizeBytes)}  ·  ${previewable ? '点击预览' : '不可预览，可作为附件发送'}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Icon(
                previewable ? LucideIcons.externalLink : LucideIcons.paperclip,
                size: 15,
                color: shadMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AttachmentPreview extends StatelessWidget {
  const _AttachmentPreview({required this.attachment, this.previewBytes});

  final AgentAttachment attachment;
  final Future<Uint8List>? previewBytes;

  @override
  Widget build(BuildContext context) {
    final isImage = _isImage(attachment.name);
    if (!isImage || previewBytes == null) {
      return Icon(
        attachmentIcon(attachment.name),
        size: 19,
        color: shadPrimary,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(clientCornerRadius(context, 8)),
      child: SizedBox(
        width: 34,
        height: 34,
        child: FutureBuilder<Uint8List>(
          future: previewBytes,
          builder: (context, snapshot) {
            if (snapshot.hasData) {
              return Image.memory(
                snapshot.data!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _fallbackIcon(),
              );
            }
            if (snapshot.hasError) return _fallbackIcon();
            return const Center(
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _fallbackIcon() => ColoredBox(
    color: shadMutedBackground,
    child: Center(
      child: Icon(
        attachmentIcon(attachment.name),
        size: 19,
        color: shadPrimary,
      ),
    ),
  );
}

class AgentQuestionOption {
  const AgentQuestionOption({required this.value, required this.label});

  final String value;
  final String label;
}

class AgentQuestionnaire extends StatefulWidget {
  const AgentQuestionnaire({
    required this.title,
    required this.prompt,
    required this.options,
    required this.onSubmit,
    this.customPlaceholder,
    this.customValidator,
    super.key,
  });

  final String title;
  final String prompt;
  final List<AgentQuestionOption> options;
  final ValueChanged<String> onSubmit;
  final String? customPlaceholder;
  final String? Function(String)? customValidator;

  @override
  State<AgentQuestionnaire> createState() => _AgentQuestionnaireState();
}

class _AgentQuestionnaireState extends State<AgentQuestionnaire> {
  final _customController = TextEditingController();
  String? _customError;
  String? _selectedOption;

  @override
  void dispose() {
    _customController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ShadCard(
      padding: const EdgeInsets.all(13),
      title: Row(
        children: [
          const Icon(LucideIcons.listChecks, color: shadPrimary, size: 17),
          const SizedBox(width: 8),
          Expanded(child: Text(widget.title)),
          const ShadBadge.secondary(child: Text('等待回复')),
        ],
      ),
      description: Text(widget.prompt),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShadRadioGroup<String>(
            key: const Key('questionnaire-options'),
            initialValue: _selectedOption,
            onChanged: (value) => setState(() => _selectedOption = value),
            items: [
              for (final option in widget.options)
                ShadRadio<String>(
                  key: Key('questionnaire-option-${option.value}'),
                  value: option.value,
                  label: Text(option.label),
                ),
            ],
          ),
          if (widget.options.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: ShadButton(
                key: const Key('questionnaire-submit-option'),
                onPressed: _selectedOption == null
                    ? null
                    : () => widget.onSubmit(_selectedOption!),
                leading: const Icon(LucideIcons.check, size: 16),
                child: const Text('提交选择'),
              ),
            ),
          ],
          if (widget.customPlaceholder != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: RoundedTextField(
                    key: const Key('questionnaire-custom-answer'),
                    controller: _customController,
                    keyboardType: TextInputType.number,
                    hintText: widget.customPlaceholder!,
                    onChanged: (_) {
                      if (_customError != null) {
                        setState(() => _customError = null);
                      }
                    },
                    onSubmitted: _submitCustom,
                  ),
                ),
                const SizedBox(width: 8),
                Tooltip(
                  message: '提交自定义答案',
                  child: ShadIconButton(
                    key: const Key('questionnaire-submit-custom'),
                    icon: const Icon(LucideIcons.arrowUp, size: 16),
                    onPressed: () => _submitCustom(_customController.text),
                  ),
                ),
              ],
            ),
            if (_customError != null) ...[
              const SizedBox(height: 6),
              Text(
                _customError!,
                style: const TextStyle(color: shadError, fontSize: 12),
              ),
            ],
          ],
        ],
      ),
    );
  }

  void _submitCustom(String value) {
    final answer = value.trim();
    if (answer.isEmpty) return;
    final error = widget.customValidator?.call(answer);
    if (error != null) {
      setState(() => _customError = error);
      return;
    }
    widget.onSubmit(answer);
  }
}

class AgentEmptyState extends StatelessWidget {
  const AgentEmptyState({
    required this.title,
    required this.description,
    this.icon = LucideIcons.inbox,
    this.mark,
    super.key,
  });

  final String title;
  final String description;
  final IconData icon;
  final Widget? mark;

  @override
  Widget build(BuildContext context) {
    return ShadCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            mark ?? Icon(icon, size: 22, color: shadMuted),
            const SizedBox(height: 9),
            Text(
              title,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              description,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

bool isAgentAttachmentPreviewable(String name) =>
    _isPdf(name) || _isImage(name);

IconData attachmentIcon(String name) {
  if (_isPdf(name)) return LucideIcons.fileText;
  if (_isImage(name)) return LucideIcons.image;
  return LucideIcons.file;
}

String formatAttachmentSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

bool _isPdf(String name) => name.toLowerCase().endsWith('.pdf');

bool _isImage(String name) => const {
  '.jpg',
  '.jpeg',
  '.png',
  '.gif',
  '.webp',
  '.bmp',
}.any(name.toLowerCase().endsWith);
