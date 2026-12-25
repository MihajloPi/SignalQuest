// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

final messengerKey = GlobalKey<ScaffoldMessengerState>();

final _notAscii = RegExp(r'[^\n\x20-\x7e]');

/// What can go on the air: printable ASCII and line breaks.
String ascii(String s) => s.replaceAll(_notAscii, '');

/// Refuses characters that [clean] removes, and says why.
class AsciiFormatter extends TextInputFormatter {
  const AsciiFormatter();

  String clean(String s) => ascii(s);

  @override
  TextEditingValue formatEditUpdate(TextEditingValue _, TextEditingValue v) {
    final text = clean(v.text);
    if (ascii(v.text) != v.text) {
      messengerKey.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text(
              'Only ASCII characters are accepted. Switch the keyboard to '
              'English.',
            ),
          ),
        );
    }
    if (text == v.text) return v;
    final cursor = v.selection.isValid
        ? clean(v.text.substring(0, v.selection.end)).length
        : text.length;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: cursor),
    );
  }
}

/// Upper case ASCII, for mode names and locators.
class UpperCaseFormatter extends AsciiFormatter {
  const UpperCaseFormatter();
  @override
  String clean(String s) => ascii(s).toUpperCase();
}

/// Keeps a callsign to A-Z, 0-9 and /.
class CallsignFormatter extends AsciiFormatter {
  const CallsignFormatter();
  @override
  String clean(String s) =>
      ascii(s).toUpperCase().replaceAll(RegExp('[^A-Z0-9/]'), '');
}
