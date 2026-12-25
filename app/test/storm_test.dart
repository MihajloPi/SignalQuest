// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:fldigi_mobile/locator.dart';
import 'package:fldigi_mobile/storm.dart';
import 'package:fldigi_mobile/weather.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 7, 1, 15, 30);
  StormReport judge(StormData data, {StormReport? previous, DateTime? at}) =>
      judgeStorms(data, now: at ?? now, previous: previous);
  StormData cells(List<StormCell> list) => StormData(cells: list);

  test('a clear sky is quiet', () {
    final r = judge(const StormData());
    expect(r.level, StormLevel.none);
    expect(r.text, isEmpty);
    expect(r.needsNotice, isFalse);
  });

  test('the distance decides', () {
    expect(judge(cells(const [StormCell(75, 270)])).level, StormLevel.watch);
    final near = judge(cells(const [StormCell(75, 270), StormCell(25, 180)]));
    expect(near.level, StormLevel.warning);
    expect(near.text, 'Thunderstorm about 25 km S');
    expect(near.km, 25);
    expect(
      judge(cells(const [StormCell(0, 0)])).text,
      'Thunderstorm at your place',
    );
  });

  test('coming closer is a warning, going away is not', () {
    final far = judge(cells(const [StormCell(75, 270)]));
    final later = now.add(const Duration(minutes: 10));
    final closer = judge(
      cells(const [StormCell(50, 270)]),
      previous: far,
      at: later,
    );
    expect(closer.level, StormLevel.warning);
    expect(closer.text, contains('coming closer'));
    final away = judge(
      cells(const [StormCell(75, 90)]),
      previous: judge(cells(const [StormCell(50, 90)])),
      at: later,
    );
    expect(away.level, StormLevel.watch);
    // After a long gap it is not known to be the same storm.
    final gap = judge(
      cells(const [StormCell(50, 270)]),
      previous: far,
      at: now.add(const Duration(hours: 3)),
    );
    expect(gap.level, StormLevel.watch);
  });

  test('the forecast warns ahead', () {
    StormReport at(Duration wait) =>
        judge(StormData(forecast: [now.add(wait)]));
    expect(at(const Duration(minutes: 30)).level, StormLevel.warning);
    expect(at(const Duration(minutes: 30)).text, contains('16:00'));
    expect(at(const Duration(minutes: -30)).level, StormLevel.warning);
    expect(at(const Duration(hours: 5)).level, StormLevel.watch);
    expect(at(const Duration(hours: 20)).level, StormLevel.none);
  });

  test('official warnings about other weather are left out', () {
    int seconds(int hours) =>
        now.add(Duration(hours: hours)).millisecondsSinceEpoch ~/ 1000;
    Map<String, Object?> alert(String event, List<String> tags) => {
      'sender_name': 'RHMS Serbia',
      'event': event,
      'start': seconds(-1),
      'end': seconds(5),
      'description': '',
      'tags': tags,
    };
    StormReport of(Map<String, Object?> a) => judge(
      parseOneCall({
        'alerts': [a],
      }, const []),
    );
    expect(
      of(alert('Snow and Ice yellow', ['Snow/Ice'])).level,
      StormLevel.none,
    );
    final yellow = of(alert('Thunderstorm yellow', ['Thunderstorm']));
    expect(yellow.level, StormLevel.watch);
    expect(yellow.text, 'RHMS Serbia: Thunderstorm yellow, 14:30-20:30');
    expect(of(alert('Orange', ['Thunderstorm'])).level, StormLevel.warning);
  });

  test('thunderstorm hours are found in the forecast', () {
    Map<String, Object?> hour(int hours, int id) => {
      'dt': now.add(Duration(hours: hours)).millisecondsSinceEpoch ~/ 1000,
      'weather': [
        {'id': id},
      ],
    };
    final data = parseOneCall({
      'hourly': [hour(1, 500), hour(2, 211), hour(3, 300)],
    }, const []);
    expect(data.forecast, [now.add(const Duration(hours: 2))]);
  });

  test('notices are not repeated without a reason', () {
    final storm = cells(const [StormCell(50, 0)]);
    final first = judge(storm);
    expect(first.needsNotice, isTrue);
    final saved = StormReport.parse(first.notified().toJson())!;
    final same = judge(
      storm,
      previous: saved,
      at: now.add(const Duration(minutes: 10)),
    );
    expect(same.needsNotice, isFalse);
    expect(
      judge(
        cells(const [StormCell(25, 0)]),
        previous: same,
        at: now.add(const Duration(minutes: 20)),
      ).needsNotice,
      isTrue,
    );
    expect(
      judge(
        storm,
        previous: same,
        at: now.add(const Duration(hours: 7)),
      ).needsNotice,
      isTrue,
    );
    expect(StormReport.parse('{"level":"x"}'), isNull);
  });

  group('asking', () {
    const nis = GeoPoint(43.32, 21.9);
    Map<String, Object?> weather(int id) => {
      'weather': [
        {'id': id, 'description': 'x', 'icon': '11d'},
      ],
      'main': {'temp': 20},
    };
    Future<(StormData, int)> ask({
      int oneCall = 200,
      int broken = 0,
      WeatherReport? here,
    }) async {
      var calls = 0;
      final data = await StormService.collect(
        nis,
        here: here,
        get: (path, p, more) async {
          if (path.contains('onecall')) {
            return (oneCall, <String, Object?>{'hourly': <Object>[]});
          }
          if (calls++ < broken) throw const SocketException('');
          // A storm in the west, more than 40 km away.
          final west = (bearing(nis, p) - 270).abs() < 5;
          return (200, weather(west && distanceKm(nis, p) > 40 ? 201 : 803));
        },
      );
      return (data, calls);
    }

    test('finds the storm in the west', () async {
      final (data, calls) = await ask();
      expect(calls, 25);
      expect(data.cells.map((c) => (c.km, c.degrees)), [
        (50.0, 270.0),
        (75.0, 270.0),
      ]);
      expect(data.here!.temperature, 20);
      expect(judge(data).text, 'Thunderstorm about 50 km W');
    });

    test('does not ask again for a known place', () async {
      final (_, calls) = await ask(here: WeatherReport.fromJson(weather(800)));
      expect(calls, 24);
    });

    test('works without the One Call subscription', () async {
      final (data, _) = await ask(oneCall: 401);
      expect(data.hasForecast, isFalse);
      expect(data.cells, hasLength(2));
    });

    test('does not call it safe when too much is missing', () async {
      await expectLater(ask(broken: 10), throwsA(isA<WeatherException>()));
      await expectLater(ask(oneCall: 500), throwsA(isA<WeatherException>()));
    });
  });

  test('the points lie on rings around the station', () {
    const nis = GeoPoint(43.32, 21.9);
    final points = StormService.pointsAround(nis);
    expect(points, hasLength(25));
    for (final (p, cell) in points) {
      expect(distanceKm(nis, p), closeTo(cell.km, 0.5));
      if (cell.km > 0) {
        final off = (bearing(nis, p) - cell.degrees + 540) % 360 - 180;
        expect(off, closeTo(0, 1));
      }
    }
  });
}
