// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Reed-Solomon code over GF(256), with polynomial 0x11d and roots from
/// alpha^0. Corrects errors at unknown and erasures at known places.
library;

import 'dart:typed_data';

final _exp = _makeExp();
final _log = _makeLog();

Uint8List _makeExp() {
  final table = Uint8List(510);
  var x = 1;
  for (var i = 0; i < 255; i++) {
    table[i] = table[i + 255] = x;
    x <<= 1;
    if (x > 255) x ^= 0x11d;
  }
  return table;
}

Uint8List _makeLog() {
  final table = Uint8List(256);
  for (var i = 0; i < 255; i++) {
    table[_exp[i]] = i;
  }
  return table;
}

int _multiply(int a, int b) => a == 0 || b == 0 ? 0 : _exp[_log[a] + _log[b]];

int _divide(int a, int b) => a == 0 ? 0 : _exp[_log[a] + 255 - _log[b]];

int _power(int exponent) => _exp[exponent % 255];

/// Polynomials here have the lowest power first.
int _evaluate(List<int> polynomial, int x) {
  var y = 0;
  for (var i = polynomial.length - 1; i >= 0; i--) {
    y = _multiply(y, x) ^ polynomial[i];
  }
  return y;
}

List<int> _product(List<int> a, List<int> b) {
  final result = List.filled(a.length + b.length - 1, 0);
  for (var i = 0; i < a.length; i++) {
    for (var j = 0; j < b.length; j++) {
      result[i + j] ^= _multiply(a[i], b[j]);
    }
  }
  return result;
}

/// The [count] parity bytes to append to [data]. Together they must not be
/// longer than 255 bytes.
Uint8List rsParity(List<int> data, int count) {
  assert(data.length + count <= 255);
  var generator = [1];
  for (var i = 0; i < count; i++) {
    generator = _product(generator, [_power(i), 1]);
  }
  final remainder = Uint8List(count);
  for (final byte in data) {
    final factor = byte ^ remainder[0];
    for (var i = 0; i < count; i++) {
      final next = i + 1 < count ? remainder[i + 1] : 0;
      remainder[i] = next ^ _multiply(factor, generator[count - 1 - i]);
    }
  }
  return remainder;
}

/// Corrects [codeword], whose last [parity] bytes are the parity, in place.
/// [erasures] are the indices of bytes known to be missing. Returns false if
/// there are too many errors.
bool rsCorrect(
  Uint8List codeword,
  int parity, [
  List<int> erasures = const [],
]) {
  final n = codeword.length;
  if (erasures.length > parity) return false;
  List<int> syndromes() => [
    for (var i = 0; i < parity; i++)
      codeword.fold(0, (sum, byte) => _multiply(sum, _power(i)) ^ byte),
  ];
  final s = syndromes();
  if (s.every((v) => v == 0)) return true;

  // Berlekamp-Massey, starting from the locator of the erasures.
  var locator = [1];
  for (final index in erasures) {
    locator = _product(locator, [1, _power(n - 1 - index)]);
  }
  var previous = [...locator];
  var degree = erasures.length;
  for (var i = erasures.length; i < parity; i++) {
    var discrepancy = 0;
    for (var j = 0; j < locator.length && j <= i; j++) {
      discrepancy ^= _multiply(locator[j], s[i - j]);
    }
    previous = [0, ...previous];
    if (discrepancy == 0) continue;
    final next = [
      for (var j = 0; j < locator.length || j < previous.length; j++)
        (j < locator.length ? locator[j] : 0) ^
            _multiply(discrepancy, j < previous.length ? previous[j] : 0),
    ];
    if (2 * degree <= i + erasures.length) {
      degree = i + 1 + erasures.length - degree;
      previous = [for (final c in locator) _divide(c, discrepancy)];
    }
    locator = next;
  }
  while (locator.last == 0) {
    locator.removeLast();
  }
  final errors = locator.length - 1;
  if (2 * errors - erasures.length > parity) return false;

  // Forney: the size of the error at each root of the locator.
  final evaluator = _product(s, locator).sublist(0, parity);
  var found = 0;
  for (var index = 0; index < n; index++) {
    final x = _power(n - 1 - index);
    final inverse = _power(255 - (n - 1 - index) % 255);
    if (_evaluate(locator, inverse) != 0) continue;
    found++;
    var derivative = 0;
    for (var j = 1; j < locator.length; j += 2) {
      derivative ^= _multiply(locator[j], _power(_log[inverse] * (j - 1)));
    }
    if (derivative == 0) return false;
    codeword[index] ^= _multiply(
      x,
      _divide(_evaluate(evaluator, inverse), derivative),
    );
  }
  return found == errors && syndromes().every((v) => v == 0);
}
