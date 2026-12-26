// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'locator.dart';
import 'position_page.dart';
import 'station.dart';

/// One text field per station setting.
class StationForm extends StatefulWidget {
  const StationForm({
    super.key,
    required this.controller,
    required this.values,
    required this.onChanged,
  });
  final Controller controller;
  final Map<String, String> values;
  final void Function(String key, String value) onChanged;

  @override
  State<StationForm> createState() => _StationFormState();
}

class _StationFormState extends State<StationForm> {
  late final _fields = {
    for (final f in stationFields)
      f.key: TextEditingController(text: widget.values[f.key]),
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _set(String key, String value) {
    _fields[key]!.text = value;
    widget.onChanged(key, value);
  }

  Future<void> _find() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await Navigator.of(context).push(
      MaterialPageRoute<ChosenPosition>(
        builder: (_) => PositionPage(controller: widget.controller),
      ),
    );
    if (chosen == null || !mounted) return;
    _set('myloc', chosen.locator);
    if (chosen.description.isNotEmpty) _set('myqth', chosen.description);
    _setRegion(chosen.region);
  }

  /// Replaces all three, because old ones would be of another place.
  void _setRegion(Region? region) {
    _set('mystate', region?.state ?? '');
    _set('mycountry', region?.country ?? '');
    _set('mycounty', region?.county ?? '');
  }

  /// Fills in the QTH for a locator that was typed by hand.
  Future<void> _describe(GeoPoint point) async {
    final cities = await widget.controller.cities();
    final regions = await widget.controller.regions();
    if (!mounted) return;
    _set('myqth', cities.describe(point));
    // A square of four characters is larger than most counties.
    final locator = _fields['myloc']!.text.trim();
    if (locator.length >= 6) _setRegion(regions.at(point));
  }

  String? _error(StationField field, String value) {
    if (value.isEmpty) return null;
    if (field.key == 'mycall' && !looksLikeCallsign(value)) {
      return 'A callsign has letters and a digit';
    }
    if (field.key == 'myloc' && parseMaidenhead(value) == null) {
      return 'A locator looks like JJ00 or JJ00aa';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final f in stationFields) ...[
        ValueListenableBuilder(
          valueListenable: _fields[f.key]!,
          builder: (_, value, _) => _field(f, value.text.trim()),
        ),
        if (f.key == 'myloc') _positionButtons(),
      ],
    ],
  );

  Widget _field(StationField f, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: TextField(
      key: Key(f.key),
      controller: _fields[f.key],
      onChanged: (v) => widget.onChanged(f.key, v),
      autocorrect: false,
      textInputAction: TextInputAction.next,
      keyboardType: f.key == 'mypower'
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      textCapitalization: f.upper
          ? TextCapitalization.characters
          : TextCapitalization.words,
      inputFormatters: [
        f.upper ? const CallsignFormatter() : const AsciiFormatter(),
      ],
      decoration: InputDecoration(
        labelText: f.label,
        hintText: f.hint,
        errorText: _error(f, value),
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _positionButtons() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Wrap(
      spacing: 8,
      children: [
        FilledButton.tonalIcon(
          key: const Key('find position'),
          onPressed: _find,
          icon: const Icon(Icons.my_location),
          label: const Text('Find my location'),
        ),
        ValueListenableBuilder(
          valueListenable: _fields['myloc']!,
          builder: (_, value, _) {
            final point = parseMaidenhead(value.text.trim());
            return OutlinedButton(
              key: const Key('describe locator'),
              onPressed: point == null ? null : () => _describe(point),
              child: const Text('QTH from locator'),
            );
          },
        ),
      ],
    ),
  );
}

/// Shown the first time the app starts.
class SetupPage extends StatefulWidget {
  const SetupPage({super.key, required this.controller});
  final Controller controller;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  late final _values = {...widget.controller.station};

  bool get _valid => looksLikeCallsign(_values['mycall']!.trim());

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Your station')),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  Image.asset(
                    'assets/brand/logo.png',
                    height: 132,
                    semanticLabel: 'SignalQuest',
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Text(
                      'Your callsign is needed to transmit. The other details '
                      'are used in macros and in the logbook. You can change '
                      'them later in Settings.',
                    ),
                  ),
                  const _Permissions(),
                  StationForm(
                    controller: widget.controller,
                    values: _values,
                    onChanged: (k, v) => setState(() => _values[k] = v),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              children: [
                TextButton(
                  onPressed: () => widget.controller.finishSetup(const {}),
                  child: const Text('Skip, receive only'),
                ),
                FilledButton(
                  onPressed: _valid
                      ? () => widget.controller.finishSetup(_values)
                      : null,
                  child: const Text('Continue'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Explains the questions that Android asks after the first start.
class _Permissions extends StatelessWidget {
  const _Permissions();

  @override
  Widget build(BuildContext context) => const Card(
    margin: EdgeInsets.fromLTRB(16, 0, 16, 12),
    child: Column(
      children: [
        ListTile(
          title: Text('Android will ask you for'),
          subtitle: Text('You can refuse, and change it later in App info.'),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.mic),
          title: Text('Microphone'),
          subtitle: Text('To receive. Without it you can only transmit.'),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.notifications),
          title: Text('Notifications'),
          subtitle: Text('Received pictures and thunderstorm warnings'),
        ),
        ListTile(
          dense: true,
          leading: Icon(Icons.location_on),
          title: Text('Location'),
          subtitle: Text('To find your locator, only when you ask for it'),
        ),
      ],
    ),
  );
}
