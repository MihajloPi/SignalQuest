// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Ways to support the developer. Google Play may reject apps with such links,
/// so only a build with `--dart-define=SUPPORT_LINK=true` has them.
library;

import 'package:material_ui/material_ui.dart';

const bool hasSupportLinks = bool.fromEnvironment('SUPPORT_LINK');

/// An invitation to support the developer on Ko-fi or GitHub.
class SupportCard extends StatelessWidget {
  const SupportCard({super.key, required this.onOpen});

  /// Takes the address of the page to open.
  final void Function(String url) onOpen;

  static const _kofi = 'https://ko-fi.com/mihajlopi';
  static const _github = 'https://github.com/sponsors/MihajloPi';

  static const _coral = Color(0xffff5e5b);
  static const _blue = Color(0xff72a4f2);
  static const _ink = Color(0xff14181f);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          _coral.withValues(alpha: 0.10),
          theme.colorScheme.surface,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _coral.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const _Portrait(),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Enjoying SignalQuest?',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'It is free and has no ads. A coffee helps to keep it '
                      'growing.',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('support'),
            style: FilledButton.styleFrom(
              backgroundColor: _blue,
              foregroundColor: _ink,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
              textStyle: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            onPressed: () => onOpen(_kofi),
            icon: const Icon(Icons.local_cafe),
            label: const Text('Support me on Ko-fi'),
          ),
          const SizedBox(height: 8),
          _SponsorButton(onPressed: () => onOpen(_github)),
        ],
      ),
    );
  }
}

/// Looks like the button of GitHub Sponsors.
class _SponsorButton extends StatelessWidget {
  const _SponsorButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return OutlinedButton.icon(
      key: const Key('sponsor'),
      style: OutlinedButton.styleFrom(
        backgroundColor: dark
            ? const Color(0xff212830)
            : const Color(0xfff6f8fa),
        foregroundColor: dark
            ? const Color(0xfff0f6fc)
            : const Color(0xff25292e),
        side: BorderSide(
          color: dark ? const Color(0xff3d444d) : const Color(0xffd1d9e0),
        ),
        minimumSize: const Size.fromHeight(48),
        shape: const StadiumBorder(),
        textStyle: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      onPressed: onPressed,
      icon: Icon(
        Icons.favorite_border,
        color: dark ? const Color(0xffdb61a2) : const Color(0xffbf3989),
      ),
      label: const Text('Sponsor on GitHub'),
    );
  }
}

/// The developer, with a cup as a badge.
class _Portrait extends StatelessWidget {
  const _Portrait();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 76,
    child: Stack(
      children: [
        Container(
          width: 70,
          height: 70,
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: SupportCard._coral,
          ),
          child: ClipOval(
            child: Image.asset(
              'assets/brand/developer.jpg',
              semanticLabel: 'The developer',
            ),
          ),
        ),
        const Positioned(
          right: 0,
          bottom: 0,
          child: CircleAvatar(
            radius: 14,
            backgroundColor: SupportCard._coral,
            child: Icon(Icons.local_cafe, color: Colors.white, size: 17),
          ),
        ),
      ],
    ),
  );
}
