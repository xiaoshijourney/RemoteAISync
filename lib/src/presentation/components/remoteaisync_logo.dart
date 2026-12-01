import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class RemoteAISyncLogo extends StatelessWidget {
  const RemoteAISyncLogo({super.key, this.size = 34});

  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.24),
    child: SvgPicture.asset(
      'assets/branding/remoteaisync_icon_selected_transparent.svg',
      width: size,
      height: size,
      fit: BoxFit.contain,
    ),
  );
}
