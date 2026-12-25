// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The page for supporting the developer, or null. Google Play may reject apps
/// with such links, so only a build with `--dart-define=SUPPORT_LINK=true` has
/// it.
library;

const String? supportUrl = bool.fromEnvironment('SUPPORT_LINK')
    ? 'https://ko-fi.com/mihajlopi'
    : null;
