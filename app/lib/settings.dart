// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'file_modes.dart';
import 'look.dart';
import 'macros.dart';
import 'macros_page.dart';
import 'picture_gallery.dart';
import 'platform.dart';
import 'station_form.dart';
import 'support.dart';
import 'waterfall_colors.dart';
import 'weather_sheet.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.controller});
  final Controller controller;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  Controller get c => widget.controller;

  Widget _switch(String title, String subtitle, String option) =>
      SwitchListTile(
        title: Text(title),
        subtitle: Text(subtitle),
        value: c.options[option] != 0,
        onChanged: (v) => c.setOption(option, v ? 1 : 0),
      );

  Widget _slider(
    String title,
    String option,
    double min,
    double max,
    String unit, {
    void Function(double)? onChanged,
  }) {
    final v = c.options[option]!.clamp(min, max).toDouble();
    return ListTile(
      title: Text('$title: ${v.round()}$unit'),
      subtitle: Slider(
        value: v,
        min: min,
        max: max,
        divisions: (max - min).round(),
        onChanged: (v) => onChanged == null
            ? c.setOption(option, v.roundToDouble())
            : onChanged(v.roundToDouble()),
      ),
    );
  }

  Widget _choice(String title, String option, List<String> labels) => ListTile(
    title: Text(title),
    trailing: DropdownButton<int>(
      value: c.options[option]!.toInt(),
      items: [
        for (final (i, label) in labels.indexed)
          DropdownMenuItem(value: i, child: Text(label)),
      ],
      onChanged: (v) => c.setOption(option, v!.toDouble()),
    ),
  );

  Widget _audioPort(String title, {required bool input}) {
    final port = input ? c.inputPort : c.outputPort;
    final device = c.audioDevice(input: input);
    String label(AudioPort p) => p == AudioPort.phone
        ? (input ? 'Phone microphone' : 'Phone speaker')
        : p.label;
    return ListTile(
      title: Text(title),
      subtitle: Text(
        device == null
            ? (port == AudioPort.auto ? 'Chosen by Android' : 'Not connected')
            : 'Using ${device.name}',
      ),
      trailing: DropdownButton<AudioPort>(
        key: Key(input ? 'audio_in' : 'audio_out'),
        value: port,
        items: [
          for (final p in AudioPort.values)
            DropdownMenuItem(value: p, child: Text(label(p))),
        ],
        onChanged: (p) => c.setAudioPort(p!, input: input),
      ),
    );
  }

  static const _pictureQualities = [
    (7.0, 'Fine, slow'),
    (10.0, 'Normal'),
    (15.0, 'Coarse, fast'),
  ];

  bool _showKey = false;

  List<Widget> _weather() => [
    _heading('Weather'),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: TextFormField(
        key: const Key('weather_key'),
        initialValue: c.weatherKey,
        onChanged: c.setWeatherKey,
        obscureText: !_showKey,
        autocorrect: false,
        enableSuggestions: false,
        inputFormatters: const [AsciiFormatter()],
        decoration: InputDecoration(
          suffixIcon: IconButton(
            tooltip: _showKey ? 'Hide the key' : 'Show the key',
            onPressed: () => setState(() => _showKey = !_showKey),
            icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
          ),
          labelText: 'OpenWeatherMap API key',
          helperText:
              'Free from openweathermap.org. The macro tag <WX> sends the '
              'weather at your locator.',
          helperMaxLines: 2,
          border: const OutlineInputBorder(),
        ),
      ),
    ),
    ListTile(
      leading: const Icon(Icons.wb_sunny_outlined),
      title: const Text('Show the weather now'),
      onTap: () => showWeather(context, c),
    ),
    SwitchListTile(
      key: const Key('storm_watch'),
      secondary: const Icon(Icons.thunderstorm),
      title: const Text('Thunderstorm warning'),
      subtitle: Text(
        c.storms.enabled
            ? stormStatus(c)
            : 'Checks the weather up to 75 km around your locator every 10 to '
                  '15 minutes, also when the app is closed',
      ),
      value: c.storms.enabled,
      onChanged: (v) => unawaited(c.setStormWatch(on: v)),
    ),
  ];

  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      text,
      style: TextStyle(color: Theme.of(context).colorScheme.primary),
    ),
  );

  Future<void> _openSupport(String url) async {
    if (await c.platform.openPage(url) || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('No browser was found for $url')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Settings')),
    body: ListenableBuilder(
      listenable: Listenable.merge([c, c.look, c.waterfallColors]),
      builder: (context, _) => ListView(
        children: [
          _heading('Appearance'),
          ListTile(
            title: const Text('Look'),
            subtitle: c.look.value == AppLook.standard
                ? const Text('Light or dark, as set in Android')
                : null,
            trailing: DropdownButton<AppLook>(
              key: const Key('look'),
              value: c.look.value,
              items: [
                for (final look in AppLook.values)
                  DropdownMenuItem(value: look, child: Text(look.label)),
              ],
              onChanged: (look) => c.setLook(look!),
            ),
          ),
          ListTile(
            key: const Key('waterfall_colors'),
            title: const Text('Waterfall colors'),
            subtitle: Text(
              [
                c.waterfallColors.value.name,
                if (c.waterfallColors.value.author != null)
                  'by ${c.waterfallColors.value.credit}',
              ].join(' '),
            ),
            trailing: WaterfallColorsPreview(c.waterfallColors.value),
            onTap: () => chooseWaterfallColors(context, c),
          ),
          _heading('Station'),
          StationForm(
            controller: c,
            values: c.station,
            onChanged: c.setStation,
          ),
          ListTile(
            title: const Text('Send QTH as'),
            subtitle: const Text('When a macro sends your QTH'),
            trailing: DropdownButton<QthStyle>(
              key: const Key('qth_style'),
              value: c.qthStyle,
              items: [
                for (final style in QthStyle.values)
                  DropdownMenuItem(value: style, child: Text(style.label)),
              ],
              onChanged: (style) => c.setQthStyle(style!),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.smart_button_outlined),
            title: const Text('Macros'),
            subtitle: const Text('Add and edit your own text buttons'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MacrosPage(controller: c),
              ),
            ),
          ),
          ..._weather(),
          _heading('Audio'),
          _audioPort('Audio input', input: true),
          _audioPort('Audio output', input: false),
          _heading('Receive'),
          _switch(
            'Squelch',
            'Only show text when the signal is good enough',
            'squelch_on',
          ),
          _slider('Squelch level', 'squelch', 0, 100, ''),
          _switch('AFC', 'Follow a drifting signal', 'afc'),
          _switch('Reverse', 'Swap mark and space, or sidebands', 'reverse'),
          SwitchListTile(
            key: const Key('background'),
            title: const Text('Receive in the background'),
            subtitle: const Text(
              'Keeps using the microphone when the app is not on the screen, '
              'and saves received pictures. Only the chosen mode is received, '
              'or any that Auto recognizes.',
            ),
            value: c.background,
            onChanged: c.setBackground,
          ),
          _switch(
            'Detect RSID',
            'Change mode and frequency when a station identifies its mode. '
                'In the background only with Auto.',
            'rsid_rx',
          ),
          _heading('Transmit'),
          _slider('Transmit level', 'tx_level', -30, 0, ' dB'),
          _slider('CW speed', 'cw_wpm', 5, 60, ' WPM', onChanged: c.setCwSpeed),
          SwitchListTile(
            title: const Text('Match CW speed'),
            subtitle: const Text('Send at the speed of the other station'),
            value: c.options['cw_match'] != 0,
            onChanged: c.setCwMatch,
          ),
          _switch(
            'Send RSID',
            'Identify the mode at the start of each transmission',
            'rsid_tx',
          ),
          ListTile(
            title: const Text('KG-STV picture quality'),
            trailing: DropdownButton<double>(
              value: c.options['kgstv_scale'],
              items: [
                for (final (value, label) in _pictureQualities)
                  DropdownMenuItem(value: value, child: Text(label)),
              ],
              onChanged: (v) => c.setOption('kgstv_scale', v!),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Received and sent pictures'),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PicturesPage(controller: c),
              ),
            ),
          ),
          _heading('RTTY custom'),
          _choice('Speed', 'rtty_baud', [
            for (final baud in rttyBauds) '$baud baud',
          ]),
          _choice('Shift', 'rtty_shift', const [
            '23 Hz',
            '85 Hz',
            '160 Hz',
            '170 Hz',
            '182 Hz',
            '200 Hz',
            '240 Hz',
            '350 Hz',
            '425 Hz',
            '850 Hz',
          ]),
          _choice('Characters', 'rtty_bits', const [
            '5 bits (Baudot)',
            '7 bits (ASCII)',
            '8 bits (ASCII)',
          ]),
          ListTile(
            leading: Image.asset('assets/brand/logo.png', width: 48),
            title: const Text('SignalQuest'),
            subtitle: const Text(
              'Based on fldigi by Dave Freese, W1HKJ, and others. '
              'Free software under the GNU GPL, version 3 or later. '
              'Tap for all licences.',
            ),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'SignalQuest',
              applicationIcon: Image.asset('assets/brand/logo.png', width: 96),
              applicationLegalese:
                  'Comes with ABSOLUTELY NO WARRANTY. You may pass it on under '
                  'the terms of the GNU GPL, version 3 or later.',
            ),
          ),
          if (supportUrl case final url?)
            ListTile(
              key: const Key('support'),
              leading: const Icon(Icons.favorite_border),
              title: const Text('Support the developer'),
              subtitle: const Text('Opens Ko-fi in the browser'),
              onTap: () => _openSupport(url),
            ),
          const ListTile(
            title: Text(
              'City names: GeoNames.org, CC BY 4.0. Map: Natural Earth. SSTV: MMSSTV by Makoto '
              'Mori, JE3HHT. KG-STV: Open KG-STV. Waterfall colors: SDR++ by '
              'Alexandre Rouma and the authors named with them.',
            ),
          ),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text(
              'Audio goes to the current Android output. Use the VOX of '
              'the radio or interface to key the transmitter.',
            ),
          ),
        ],
      ),
    ),
  );
}
