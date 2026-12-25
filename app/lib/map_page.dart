// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'engine.dart';
import 'locator.dart';
import 'logbook.dart';
import 'world.dart';

/// Shows where the other station is, and both ways of the signal to it.
class MapPage extends StatefulWidget {
  const MapPage({super.key, required this.controller, required this.contact});
  final Controller controller;

  /// The contact in progress or a logged one.
  final Contact contact;

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  Controller get c => widget.controller;

  late final _place = TextEditingController(text: _knownPlace());
  WorldOutline? _world;
  Cities? _cities;

  bool _flat = false;
  GeoPoint _centre = const GeoPoint(20, 0);
  double _zoom = 1;
  double _startZoom = 1;

  static const _maxZoom = 12.0;

  GeoPoint? _own;
  List<City> _choices = const [];
  MapStation? _other;
  ({SignalPath short, SignalPath long})? _paths;
  List<MapStation> _stations = const [];

  String _knownPlace() {
    final locator = widget.contact['GRIDSQUARE'] ?? '';
    return locator.isNotEmpty ? locator : widget.contact['QTH'] ?? '';
  }

  /// A locator that the other station may have sent.
  late final String? _heard = findLocator(
    [
      for (final e in c.log)
        if (e.kind == TextKind.rx) e.text,
    ].join('\n'),
    own: c.station['myloc']!,
  );

  @override
  void initState() {
    super.initState();
    _find();
    _load();
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final world = await c.world();
    final cities = await c.cities();
    if (!mounted) return;
    setState(() {
      _world = world;
      _cities = cities;
      _find();
    });
  }

  /// Finds the station by the locator or the city in the text field.
  void _find([City? chosen]) {
    _own = parseMaidenhead(c.station['myloc']!);
    final text = _place.text.trim();
    var position = parseMaidenhead(text);
    if (chosen != null) {
      position = chosen.position;
    } else if (position != null) {
      _choices = const [];
    } else {
      _choices = _cities?.named(text, _own ?? const GeoPoint(0, 0)) ?? const [];
      position = _choices.firstOrNull?.position;
    }
    final call = widget.contact['CALL'] ?? '';
    _other = position == null
        ? null
        : MapStation(call.isEmpty ? text : call, position);
    final own = _own;
    _paths = own == null || position == null
        ? null
        : signalPaths(own, position);
    _stations = [
      if (own != null)
        MapStation(
          c.station['mycall']!.isEmpty ? 'Me' : c.station['mycall']!,
          own,
        ),
      ?_other,
    ];
    _show();
  }

  /// Turns the globe so that both stations can be seen.
  void _show() {
    _zoom = 1;
    final paths = _paths;
    if (paths == null) {
      _centre = _other?.position ?? _own ?? _centre;
      return;
    }
    final short = paths.short;
    _centre = destination(_own!, short.bearing, short.km / 2);
    // Neighbours would be a single point on the whole globe.
    _zoom = (5000 / math.max(short.km, 1)).clamp(1.0, 6.0);
  }

  void _useLocator(String locator) => setState(() {
    _place.text = locator;
    if (identical(widget.contact, c.qso)) c.setQso('GRIDSQUARE', locator);
    _find();
  });

  void _onPlace(String text) => setState(() {
    if (identical(widget.contact, c.qso) && parseMaidenhead(text) != null) {
      c.setQso('GRIDSQUARE', text);
    }
    _find();
  });

  @override
  Widget build(BuildContext context) {
    final call = widget.contact['CALL'] ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(call.isEmpty ? 'Map' : call),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<bool>(
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Globe')),
                ButtonSegment(value: true, label: Text('Map')),
              ],
              selected: {_flat},
              onSelectionChanged: (s) => setState(() => _flat = s.single),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(child: _earth()),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: _details(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _earth() {
    final world = _world;
    if (world == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_flat) {
      return InteractiveViewer(
        maxScale: 10,
        child: Center(
          child: AspectRatio(
            aspectRatio: 2,
            child: CustomPaint(
              key: const Key('flat map'),
              painter: FlatMapPainter(
                world: world,
                stations: _stations,
                short: _paths?.short,
                long: _paths?.long,
              ),
            ),
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (_, box) => GestureDetector(
        key: const Key('globe'),
        onScaleStart: (_) => _startZoom = _zoom,
        onScaleUpdate: (d) => setState(() {
          _zoom = (_startZoom * d.scale).clamp(1.0, _maxZoom);
          final degrees =
              180 / math.pi / GlobePainter.radius(box.biggest, _zoom);
          final lon = _centre.longitude - d.focalPointDelta.dx * degrees;
          _centre = GeoPoint(
            (_centre.latitude + d.focalPointDelta.dy * degrees).clamp(-90, 90),
            (lon + 540) % 360 - 180,
          );
        }),
        onDoubleTap: () => setState(_show),
        child: CustomPaint(
          size: box.biggest,
          painter: GlobePainter(
            world: world,
            centre: _centre,
            zoom: _zoom,
            stations: _stations,
            short: _paths?.short,
            long: _paths?.long,
          ),
        ),
      ),
    );
  }

  Widget _details() {
    final heard = _heard;
    final paths = _paths;
    final own = _own;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          key: const Key('their place'),
          controller: _place,
          inputFormatters: const [AsciiFormatter()],
          onChanged: _onPlace,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Their locator or city',
            hintText: 'JJ00aa or Paris',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        if (heard != null && heard != _place.text)
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              label: Text('Use $heard from the received text'),
              onPressed: () => _useLocator(heard),
            ),
          ),
        if (_choices.length > 1)
          Wrap(
            spacing: 6,
            children: [
              for (final city in _choices.take(6))
                ChoiceChip(
                  label: Text(
                    own == null
                        ? maidenhead(city.position)
                        : '${distanceKm(own, city.position).round()} km '
                              '${compassPoint(bearing(own, city.position))}',
                  ),
                  selected: _other?.position == city.position,
                  onSelected: (_) => setState(() => _find(city)),
                ),
            ],
          ),
        const SizedBox(height: 8),
        if (own == null)
          const Text('Fill in your own locator in Settings to see the paths.')
        else if (_place.text.trim().isEmpty)
          const Text('Enter where the other station is.')
        else if (paths == null)
          const Text('This is neither a locator nor a known city.')
        else ...[
          _path('Short path', paths.short, shortPathColor),
          _path('Long path', paths.long, longPathColor),
          Text(
            'Along the ground at the speed of light. Reflections from the '
            'ionosphere make the way a little longer.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }

  Widget _path(String label, SignalPath path, Color color) {
    final degrees = path.bearing.round() % 360;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(width: 18, height: 4, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(label),
                Text(
                  '${path.km.round()} km   $degrees° '
                  '${compassPoint(path.bearing)}   '
                  '${path.milliseconds.toStringAsFixed(1)} ms',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
