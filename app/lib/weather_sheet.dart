// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The current weather, large and with pictures.
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'locator.dart';
import 'weather.dart';

/// The Material icon for one of OpenWeatherMap's icon codes.
IconData weatherIcon(String code) {
  final night = code.endsWith('n');
  return switch (code.isEmpty ? '' : code.substring(0, code.length - 1)) {
    '01' => night ? Icons.bedtime : Icons.sunny,
    '02' => night ? Icons.nights_stay : Icons.wb_cloudy,
    '09' => Icons.grain,
    '10' => Icons.umbrella,
    '11' => Icons.thunderstorm,
    '13' => Icons.ac_unit,
    '50' => Icons.foggy,
    _ => Icons.cloud,
  };
}

Color _color(String code, ColorScheme scheme) => switch (code) {
  '01d' => Colors.orange,
  '01n' || '02n' => Colors.indigo.shade300,
  '11d' || '11n' => Colors.deepPurple.shade300,
  '13d' || '13n' => Colors.lightBlue,
  _ => scheme.primary,
};

Future<void> showWeather(BuildContext context, Controller controller) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _WeatherSheet(controller: controller),
    );

class _WeatherSheet extends StatefulWidget {
  const _WeatherSheet({required this.controller});
  final Controller controller;

  @override
  State<_WeatherSheet> createState() => _WeatherSheetState();
}

class _WeatherSheetState extends State<_WeatherSheet> {
  WeatherReport? _report;
  String _error = '';
  String _place = '';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_findPlace());
  }

  Future<void> _load() async {
    try {
      final report = await widget.controller.weather();
      if (mounted) setState(() => _report = report);
    } on WeatherException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _findPlace() async {
    final point = parseMaidenhead(widget.controller.station['myloc']!);
    if (point == null) return;
    final cities = await widget.controller.cities();
    if (mounted) setState(() => _place = cities.describe(point));
  }

  Widget _value(IconData icon, String label, String value) => ListTile(
    dense: true,
    leading: Icon(icon),
    title: Text(label),
    trailing: Text(value, style: Theme.of(context).textTheme.bodyLarge),
  );

  List<Widget> _values(WeatherReport r) => [
    if (r.feelsLike case final v?)
      _value(Icons.thermostat, 'Feels like', '${v.round()}\u00b0C'),
    if (r.humidity case final v?)
      _value(Icons.water_drop, 'Humidity', '${v.round()}%'),
    if (r.pressure case final v?)
      _value(Icons.speed, 'Pressure', '${v.round()} hPa'),
    if (r.windSpeed case final v?)
      _value(
        Icons.air,
        'Wind',
        [
          '${v.round()} m/s',
          if (r.windDirection case final d?) compassPoint(d),
        ].join(' '),
      ),
    if (r.clouds case final v?) _value(Icons.cloud, 'Clouds', '${v.round()}%'),
    if (r.visibility case final v?)
      _value(
        Icons.visibility,
        'Visibility',
        '${(v / 1000).toStringAsFixed(v < 10000 ? 1 : 0)} km',
      ),
  ];

  Widget _summary(WeatherReport r) {
    final theme = Theme.of(context);
    final description = r.description;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          weatherIcon(r.icon),
          size: 88,
          color: _color(r.icon, theme.colorScheme),
        ),
        const SizedBox(width: 20),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (r.temperature case final v?)
                Text(
                  '${v.round()}\u00b0C',
                  style: theme.textTheme.displayMedium,
                ),
              if (description.isNotEmpty)
                Text(
                  description[0].toUpperCase() + description.substring(1),
                  style: theme.textTheme.titleMedium,
                ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = _report;
    final time = report?.time;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.location_city),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _place.isEmpty
                        ? widget.controller.station['myloc']!
                        : _place,
                    key: const Key('weather place'),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_error.isNotEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error, textAlign: TextAlign.center),
              )
            else if (report == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              )
            else ...[
              _summary(report),
              const SizedBox(height: 12),
              ..._values(report),
              const SizedBox(height: 8),
              Text(
                [
                  if (time != null)
                    'Measured at ${TimeOfDay.fromDateTime(time).format(context)}',
                  'OpenWeatherMap',
                ].join(', '),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
