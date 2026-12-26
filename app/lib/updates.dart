// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Looks for a newer version of the app on GitHub.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// App shops install updates themselves, so a build for them is made with
/// `--dart-define=UPDATE_CHECK=false` and does not have the check.
const bool hasUpdateCheck = bool.fromEnvironment(
  'UPDATE_CHECK',
  defaultValue: true,
);

/// A version such as 1.0.5.
class Version implements Comparable<Version> {
  const Version(this.major, this.minor, this.patch);

  /// Null if [text] is not a version, with or without a "v" before it.
  static Version? parse(String text) {
    final m = RegExp(r'^v?(\d{1,6})\.(\d{1,6})\.(\d{1,6})$').firstMatch(text);
    if (m == null) return null;
    return Version(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  final int major, minor, patch;

  /// Made here and not taken from the answer, so that it leads nowhere else.
  String get page =>
      'https://github.com/MihajloPi/SignalQuest/releases/tag/v$this';

  @override
  int compareTo(Version other) => major != other.major
      ? major.compareTo(other.major)
      : minor != other.minor
      ? minor.compareTo(other.minor)
      : patch.compareTo(other.patch);

  @override
  String toString() => '$major.$minor.$patch';
}

class UpdateService {
  static const _timeout = Duration(seconds: 15);

  /// The newest published version, or null if it cannot be found out.
  Future<Version?> latest() async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(
        Uri.https(
          'api.github.com',
          '/repos/MihajloPi/SignalQuest/releases/latest',
        ),
      );
      request.headers.set('Accept', 'application/vnd.github+json');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) return null;
      return parse(
        await response.transform(utf8.decoder).join().timeout(_timeout),
      );
    } on Exception {
      return null; // mostly no internet, which is normal in the field
    } finally {
      client.close(force: true);
    }
  }

  static Version? parse(String answer) {
    try {
      final json = jsonDecode(answer);
      final tag = json is Map ? json['tag_name'] : null;
      return tag is String ? Version.parse(tag) : null;
    } on FormatException {
      return null;
    }
  }
}
