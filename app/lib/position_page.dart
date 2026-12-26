// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'locator.dart';
import 'positioning.dart';
import 'satellite_view.dart';

/// What the user chose on [PositionPage].
class ChosenPosition {
  const ChosenPosition(this.locator, this.description, this.region);
  final String locator;
  final String description;

  /// Null if it is unknown.
  final Region? region;
}

/// Compares the network and the satellite position, and shows the satellites.
/// Returns a [ChosenPosition].
class PositionPage extends StatefulWidget {
  const PositionPage({super.key, required this.controller});
  final Controller controller;

  @override
  State<PositionPage> createState() => _PositionPageState();
}

class _PositionPageState extends State<PositionPage>
    with WidgetsBindingObserver {
  Positioning get _positioning => widget.controller.positioning;

  PositioningState _state = const PositioningState();
  StreamSubscription<Map<Object?, Object?>>? _subscription;
  Cities? _cities;
  Regions? _regions;
  bool _denied = false;

  /// When the receiver was started, and how long the first fix took.
  DateTime _started = DateTime.now();
  Duration? _firstFix;

  late Set<SatelliteSystem> _hidden = {
    for (final name
        in widget.controller.prefs.getStringList(_hiddenKey) ?? const [])
      ?SatelliteSystem.values.asNameMap()[name],
  };
  static const _hiddenKey = 'hidden_satellites';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.cities().then((cities) {
      if (mounted) setState(() => _cities = cities);
    });
    widget.controller.regions().then((regions) {
      if (mounted) setState(() => _regions = regions);
    });
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _subscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _subscription?.cancel();
      _subscription = null;
    }
    if (state == AppLifecycleState.resumed && !_denied) _start();
  }

  Future<void> _start() async {
    if (_subscription != null) return;
    final granted = await _positioning.requestPermission();
    if (!mounted) return;
    setState(() => _denied = !granted);
    if (!granted || _subscription != null) return;
    _started = DateTime.now();
    _subscription = _positioning.events().listen(
      (event) => setState(() {
        _state = _state.apply(event);
        if (_state.fixes.containsKey(PositionSource.satellite)) {
          _firstFix ??= DateTime.now().difference(_started);
        }
      }),
    );
  }

  Future<void> _filter() async {
    final hidden = await showSatelliteFilter(context, _hidden);
    if (hidden == null || !mounted) return;
    setState(() => _hidden = hidden);
    await widget.controller.prefs.setStringList(_hiddenKey, [
      for (final system in hidden) system.name,
    ]);
  }

  Future<void> _use(PositionFix fix) async {
    // The lists may still be loading.
    final cities = await widget.controller.cities();
    final regions = await widget.controller.regions();
    if (!mounted) return;
    Navigator.pop(
      context,
      ChosenPosition(
        maidenhead(fix.point),
        cities.describe(fix.point),
        regions.at(fix.point),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final satellites = [
      for (final s in _state.satellites)
        if (!_hidden.contains(s.system)) s,
    ];
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('My position'),
          actions: [
            IconButton(
              tooltip: 'Satellite filter',
              onPressed: _filter,
              icon: Badge(
                isLabelVisible: _hidden.isNotEmpty,
                child: const Icon(Icons.filter_alt_outlined),
              ),
            ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Position'),
              Tab(text: 'Sky'),
              Tab(text: 'Signals'),
            ],
          ),
        ),
        body: SafeArea(
          child: _denied
              ? _message(
                  'SignalQuest needs the location permission to find your locator.',
                  'Allow',
                  _start,
                )
              : TabBarView(
                  children: [
                    _positions(),
                    SkyPage(
                      satellites: satellites,
                      heading: _state.heading ?? 0,
                      declination: _state.declination,
                      firstFix: _firstFix,
                    ),
                    SignalsPage(
                      satellites: satellites,
                      fix: _state.fixes[PositionSource.satellite],
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _positions() => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      if (!_state.networkEnabled && !_state.satelliteEnabled)
        _message(
          'Location is turned off on this phone.',
          'Turn on',
          _positioning.openLocationSettings,
        ),
      for (final source in PositionSource.values) _fixCard(source),
      _comparison(),
    ],
  );

  Widget _message(String text, String action, VoidCallback onPressed) =>
      Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onPressed, child: Text(action)),
          ],
        ),
      );

  Widget _fixCard(PositionSource source) {
    final fix = _state.fixes[source];
    final enabled = source == PositionSource.network
        ? _state.networkEnabled
        : _state.satelliteEnabled;
    final theme = Theme.of(context);
    return Card(
      key: Key(source.name),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(source.label, style: theme.textTheme.labelLarge),
                  if (fix == null)
                    Text(
                      !enabled
                          ? 'Turned off in the phone settings'
                          : source == PositionSource.network
                          ? 'Waiting for the network…'
                          : 'Waiting for satellites. This needs a view of '
                                'the sky and can take a minute.',
                    )
                  else ...[
                    Text(
                      maidenhead(fix.point),
                      style: theme.textTheme.headlineSmall,
                    ),
                    if (_cities case final cities?)
                      Text(cities.describe(fix.point)),
                    if (_regions?.at(fix.point) case final region?)
                      Text(region.description),
                    Text(
                      '${_coordinates(fix.point)}  '
                      '±${fix.accuracy.round()} m'
                      '${fix.altitude == null ? '' : '  '
                                '${fix.altitude!.round()} m high'}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            if (fix != null)
              identical(fix, _state.best)
                  ? FilledButton(
                      onPressed: () => _use(fix),
                      child: const Text('Use'),
                    )
                  : OutlinedButton(
                      onPressed: () => _use(fix),
                      child: const Text('Use'),
                    ),
          ],
        ),
      ),
    );
  }

  static String _coordinates(GeoPoint p) =>
      '${p.latitude.abs().toStringAsFixed(5)}°${p.latitude < 0 ? 'S' : 'N'} '
      '${p.longitude.abs().toStringAsFixed(5)}°${p.longitude < 0 ? 'W' : 'E'}';

  Widget _comparison() {
    final network = _state.fixes[PositionSource.network];
    final satellite = _state.fixes[PositionSource.satellite];
    if (network == null || satellite == null) return const SizedBox();
    final metres = distanceKm(network.point, satellite.point) * 1000;
    final distance = metres < 1000
        ? '${metres.round()} m'
        : '${(metres / 1000).toStringAsFixed(1)} km';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text('The two positions are $distance apart.'),
    );
  }
}
