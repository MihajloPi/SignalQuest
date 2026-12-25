// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Runs in the background, started by StormJob.kt every quarter of an hour.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'storm.dart';

@pragma('vm:entry-point')
Future<void> stormCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('io.github.mihajlopi.signalquest/storm');
  try {
    await StormWatch(
      await SharedPreferences.getInstance(),
      StormService(),
      (report) => channel.invokeMethod('notify', stormNotice(report)),
    ).check();
  } on Exception {
    // The app shows how old the last report is.
  } finally {
    await channel.invokeMethod<void>('done');
  }
}

/// The arguments for StormNotice.kt.
Map<String, Object>? stormNotice(StormReport? report) => report == null
    ? null
    : {
        'urgent': report.level == StormLevel.warning,
        'text': [
          report.text,
          if (report.level == StormLevel.warning)
            'Consider disconnecting your antennas',
        ].join('. '),
      };
