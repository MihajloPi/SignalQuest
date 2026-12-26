// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'engine.dart';
import 'files_page.dart';
import 'logbook_page.dart';
import 'look.dart';
import 'macros.dart';
import 'macros_page.dart';
import 'map_page.dart';
import 'mode_picker.dart';
import 'picture_gallery.dart';
import 'picture_view.dart';
import 'radiogram_page.dart';
import 'rig_view.dart';
import 'sending_view.dart';
import 'settings.dart';
import 'texts_page.dart';
import 'updates.dart';
import 'waterfall.dart';
import 'weather_sheet.dart';
import 'weather.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.controller});
  final Controller controller;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  final _tx = TextEditingController();
  late final _call = TextEditingController(text: c.qso['CALL']);

  Controller get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    c.addListener(_showCall);
    c.receivedFile.addListener(_showReceivedFile);
    c.start();
  }

  /// The callsign also changes when the contact is edited or logged.
  void _showCall() {
    final call = c.qso['CALL']!;
    if (_call.text.trim() != call) _call.text = call;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Close the keyboard while still visible; otherwise its space can stay
    // reserved after coming back.
    if (state == AppLifecycleState.inactive) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    if (state == AppLifecycleState.paused) c.leave();
    if (state == AppLifecycleState.resumed) c.enter();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.removeListener(_showCall);
    c.receivedFile.removeListener(_showReceivedFile);
    _tx.dispose();
    _call.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _tx.text;
    if (text.isEmpty) return;
    _tx.clear();
    final sent = await c.transmit('$text\n');
    // Not lost if the radio did not transmit.
    if (!sent && mounted && _tx.text.isEmpty) _tx.text = text;
  }

  void _showReceivedFile() {
    final file = c.receivedFile.value;
    if (file == null) return;
    _show(
      'Received ${file.name}',
      SnackBarAction(
        label: 'Files',
        onPressed: () => _open(FilesPage(controller: c)),
      ),
    );
  }

  void _show(String text, [SnackBarAction? action]) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(text), action: action, persist: false),
        );

  SnackBarAction get _settingsAction => SnackBarAction(
    label: 'Settings',
    onPressed: () => _open(SettingsPage(controller: c)),
  );

  bool _fetchingWeather = false;

  Future<void> _macro(Macro m) async {
    var weather = '';
    if (m.text.contains(weatherTag)) {
      // Do not go on the air after a second tap or on another mode.
      if (_fetchingWeather) return;
      final mode = c.status.mode;
      _fetchingWeather = true;
      try {
        weather = (await c.weather()).text;
      } on WeatherException catch (e) {
        if (mounted) _show(e.message, _settingsAction);
        return;
      } finally {
        _fetchingWeather = false;
      }
      if (!mounted || c.transmitting || c.status.mode != mode) return;
    }
    final e = c.expand(m.text, weather: weather);
    if (e.missing == Missing.nothing) {
      c.transmit(e.text);
      return;
    }
    final theirs = e.missing == Missing.theirCall;
    _show(
      theirs
          ? "Enter the other station's callsign first"
          : 'Fill in your station details first',
      theirs ? null : _settingsAction,
    );
  }

  Future<void> _saveText() async {
    await c.saveLog();
    if (mounted) {
      _show(
        'Text saved',
        SnackBarAction(label: 'Show', onPressed: () => _showTab(2)),
      );
    }
  }

  Widget _logButton(
    String key,
    String label,
    IconData icon,
    VoidCallback onPressed,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return FilledButton.tonalIcon(
      key: Key(key),
      style: FilledButton.styleFrom(
        // Unlike Send, which the looks color differently
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        side: BorderSide.none,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label),
    );
  }

  void _clear() {
    final old = c.clearLog();
    if (old.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Text cleared'),
          duration: const Duration(seconds: 3),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => c.restoreLog(old),
          ),
        ),
      );
  }

  Future<void> _open(Widget page) async {
    // Otherwise coming back opens the keyboard again
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    _showCall();
  }

  Future<void> _pickMode() async {
    // Otherwise closing the sheet returns the focus and opens the keyboard
    FocusManager.instance.primaryFocus?.unfocus();
    final m = await showModalBottomSheet<Mode>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ModePicker(
        modes: c.engine.modes,
        current: c.status.mode,
        controller: c,
      ),
    );
    if (m != null) c.chooseMode(m.id);
  }

  void _showTab(int tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    c.tab.value = tab;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: c.tab,
    builder: (_, tab, _) => _tabs(tab),
  );

  Widget _tabs(int tab) => PopScope(
    // Back leads from the other tabs to the radio first.
    canPop: tab == 0,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _showTab(0);
    },
    child: Scaffold(
      body: IndexedStack(
        index: tab,
        sizing: StackFit.expand,
        children: [
          _radio(),
          PicturesPage(controller: c),
          TextsPage(controller: c),
        ],
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tab != 0 || !_isWide) SendingBar(controller: c),
          NavigationBar(
            height: 56,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            selectedIndex: tab,
            onDestinationSelected: _showTab,
            destinations: const [
              NavigationDestination(
                key: Key('radio_tab'),
                icon: Icon(Icons.cell_tower),
                label: 'Radio',
              ),
              NavigationDestination(
                key: Key('pictures_tab'),
                icon: Icon(Icons.photo_library_outlined),
                label: 'Pictures',
              ),
              NavigationDestination(
                key: Key('text_tab'),
                icon: Icon(Icons.notes_outlined),
                label: 'Text',
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _radio() => ListenableBuilder(
    listenable: c,
    builder: (context, _) => LookBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          // The icons of the status bar follow this color.
          backgroundColor: LookStyle.of(context) == AppLook.standard
              ? null
              : Colors.transparent,
          titleSpacing: 4,
          title: TextButton.icon(
            key: const Key('mode'),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: _pickMode,
            icon: const Icon(Icons.arrow_drop_down),
            iconAlignment: IconAlignment.end,
            label: LookReadout(
              c.waiting ? 'Auto' : c.mode?.name ?? '…',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          actions: [
            RepaintBoundary(
              child: ListenableBuilder(
                listenable: c.live,
                builder: (_, _) => LookReadout(
                  // Leaves room for the name of the mode.
                  '${c.status.frequency.round()}${_isNarrow ? '' : ' Hz'}',
                ),
              ),
            ),
            IconButton(
              tooltip: 'Files',
              visualDensity: VisualDensity.compact,
              onPressed: () => _open(FilesPage(controller: c)),
              icon: const Icon(Icons.attach_file),
            ),
            IconButton(
              tooltip: 'Logbook',
              visualDensity: VisualDensity.compact,
              onPressed: () => _open(LogbookPage(controller: c)),
              icon: const Icon(Icons.menu_book_outlined),
            ),
            IconButton(
              tooltip: 'Settings',
              visualDensity: VisualDensity.compact,
              onPressed: () => _open(SettingsPage(controller: c)),
              icon: const Icon(Icons.settings_outlined),
            ),
          ],
        ),
        body: SafeArea(child: _isWide ? _wideBody() : _narrowBody()),
      ),
    ),
  );

  bool get _isNarrow =>
      MediaQuery.sizeOf(context).width <
      MediaQuery.textScalerOf(context).scale(340);

  /// A tablet in landscape showing pictures: they get the whole height, beside
  /// the waterfall.
  bool get _isWide {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 840 && size.width > size.height;
  }

  bool get _isTyping => MediaQuery.viewInsetsOf(context).bottom > 0;

  /// Unless there is no room, as with the keyboard or on a phone in landscape.
  bool get _showsSpectrum =>
      !_isTyping && MediaQuery.sizeOf(context).height >= 640;

  bool get _sendsText => (c.mode?.canTransmit ?? true) && !_isAnalog;

  Widget _waterfall() => LookPanel(
    screen: true,
    child: WaterfallView(controller: c, spectrum: _showsSpectrum),
  );

  List<Widget> _statusBars() => [
    _Meters(controller: c),
    if (_warning case final w?) _warningBar(w),
    if (c.update case final v?) _updateBar(v),
    RigBar(rig: c.rig),
    StormBar(controller: c),
    if (_fileStatus case (final text, final progress)?)
      _fileBar(text, progress),
  ];

  Widget _narrowBody() => Column(
    children: [
      SizedBox(
        height: _isTyping
            ? 70
            : MediaQuery.sizeOf(context).shortestSide >= 600
            ? 270
            : _showsSpectrum
            ? 190
            : 150,
        child: _waterfall(),
      ),
      ..._statusBars(),
      Expanded(child: LookPanel(screen: true, child: _content())),
      if (c.mode?.group == 'CW') _cwBar(),
      if (_sendsText) ...[_macroBar(), _txBar()],
    ],
  );

  Widget _wideBody() => !_isPicture
      ? _columns(_content(), const [])
      : PictureModeView(
          controller: c,
          arrange: (picture, controls) => _columns(
            c.mode?.group == 'KG-STV'
                ? Column(
                    children: [
                      Expanded(flex: 3, child: picture),
                      Expanded(child: _LogView(controller: c)),
                    ],
                  )
                : picture,
            controls,
          ),
        );

  /// The waterfall and commands on the left, what is received and the text to
  /// send on the right.
  Widget _columns(Widget content, List<Widget> controls) => LayoutBuilder(
    builder: (context, box) => Row(
      children: [
        Expanded(
          flex: 2,
          child: Column(
            children: [
              Expanded(child: _waterfall()),
              // Scrolls if the keyboard leaves too little room.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.max(
                    0,
                    box.maxHeight - (_isTyping ? 50 : 120),
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    children: [
                      ..._statusBars(),
                      ...controls,
                      if (c.mode?.group == 'CW') _cwBar(),
                      if (_sendsText) _macroPanel(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          flex: 3,
          child: Column(
            children: [
              Expanded(child: LookPanel(screen: true, child: content)),
              if (_sendsText) _txBar(),
            ],
          ),
        ),
      ],
    ),
  );

  /// Only sends pictures.
  bool get _isAnalog => const {'SSTV', 'APT'}.contains(c.mode?.group);

  bool get _isPicture => _isAnalog || c.mode?.group == 'KG-STV';

  bool get _isFax => c.mode?.group == 'WEFAX';

  (String, double)? get _fileStatus {
    if (c.outgoing case final file?) {
      return ('Sending ${file.name}', file.progress);
    }
    if (c.incomingProgress case final progress?) {
      final name = c.incomingFile?.name;
      return ('Receiving ${name ?? 'a file'}', progress);
    }
    return null;
  }

  Widget _fileBar(String text, double progress) => InkWell(
    onTap: () => _open(FilesPage(controller: c)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        children: [
          Flexible(
            flex: 2,
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(' ${(100 * progress).round()}%  '),
          Expanded(child: LinearProgressIndicator(value: progress)),
        ],
      ),
    ),
  );

  Widget _content() {
    final mode = c.mode;
    if (_isAnalog) return PictureModeView(controller: c);
    if (mode?.group == 'KG-STV') {
      // The keyboard leaves no room for the picture.
      if (MediaQuery.viewInsetsOf(context).bottom > 0) {
        return _LogView(controller: c);
      }
      return Column(
        children: [
          Expanded(flex: 3, child: PictureModeView(controller: c)),
          Expanded(child: _LogView(controller: c)),
        ],
      );
    }
    if (_isFax) return _FaxView(controller: c);
    if (mode?.group == 'Measurement' && mode?.name != 'WWV') {
      return Center(
        child: ListenableBuilder(
          listenable: c.live,
          builder: (context, _) => Text(
            c.message.isEmpty ? 'Tap the signal in the waterfall' : c.message,
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (c.waiting && c.log.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Waiting for a signal. Text modes are recognized by their RSID, '
            'pictures in SSTV, KG-STV and APT by themselves.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (mode?.group == 'Waterfall only' && !c.waiting) {
      return const Center(child: Text('This mode only shows the waterfall'));
    }
    final raster = mode?.group == 'Hell' || mode?.name == 'WWV';
    return Stack(
      children: [
        Positioned.fill(
          child: raster
              ? ValueListenableBuilder(
                  valueListenable: c.raster,
                  builder: (_, columns, _) => RasterView(
                    columns: columns,
                    rowHeight: mode?.name == 'WWV' ? 200 : 56,
                  ),
                )
              : _LogView(controller: c),
        ),
        if (raster || c.log.isNotEmpty)
          Positioned(
            top: 4,
            right: 8,
            child: Row(
              spacing: 6,
              children: [
                if (c.log.isNotEmpty)
                  _logButton('save', 'Save', Icons.save_alt, _saveText),
                _logButton('clear', 'Clear', Icons.clear_all, _clear),
              ],
            ),
          ),
      ],
    );
  }

  String? get _warning {
    if (c.microphoneDenied) {
      return 'SignalQuest needs the microphone to receive. Allow it and try again.';
    }
    if (c.missingPort(input: true) case final port?) {
      return 'Audio input: nothing is connected to ${port.label}';
    }
    if (c.missingPort(input: false) case final port?) {
      return 'Audio output: nothing is connected to ${port.label}';
    }
    if (c.inputMissing) {
      return 'No audio input';
    }
    if (c.transmitting && !c.status.outputOk) return 'No audio output';
    if (c.rigError.isNotEmpty) return c.rigError;
    return null;
  }

  Widget _updateBar(Version version) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Version $version is available',
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
            TextButton(
              onPressed: () async {
                if (await c.platform.openPage(version.page)) c.dismissUpdate();
              },
              child: const Text('Open'),
            ),
            IconButton(
              tooltip: 'Not now',
              icon: Icon(Icons.close, color: scheme.onSecondaryContainer),
              onPressed: c.dismissUpdate,
            ),
          ],
        ),
      ),
    );
  }

  Widget _warningBar(String text) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
            ),
            if (c.microphoneDenied)
              TextButton(onPressed: c.start, child: const Text('Allow')),
          ],
        ),
      ),
    );
  }

  Widget _macroBar() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        SizedBox(
          // The hint is wider in fixed-width letters.
          width: LookStyle.of(context) == AppLook.terminal ? 144 : 104,
          child: _callField(),
        ),
        ..._contactButtons(),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 6, children: _macroChips()),
          ),
        ),
      ],
    ),
  );

  Widget _macroPanel() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _callField()),
            ..._contactButtons(),
          ],
        ),
        Wrap(spacing: 6, children: _macroChips()),
      ],
    ),
  );

  Widget _callField() => TextField(
    controller: _call,
    textCapitalization: TextCapitalization.characters,
    inputFormatters: const [CallsignFormatter()],
    onChanged: (v) => c.setQso('CALL', v),
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
    autocorrect: false,
    decoration: const InputDecoration(hintText: 'Their call', isDense: true),
  );

  List<Widget> _contactButtons() => [
    IconButton(
      tooltip: 'Log this contact',
      onPressed: () => _open(ContactPage(controller: c)),
      icon: const Icon(Icons.post_add),
    ),
    IconButton(
      tooltip: 'Map',
      onPressed: () => _open(MapPage(controller: c, contact: c.qso)),
      icon: const Icon(Icons.public),
    ),
  ];

  List<Widget> _macroChips() => [
    if (radiogramModes.contains(c.mode?.name))
      ActionChip(
        key: const Key('radiogram'),
        avatar: const Icon(Icons.art_track),
        label: const Text('Radiogram'),
        onPressed: c.transmitting
            ? null
            : () => _open(RadiogramPage(controller: c)),
      ),
    for (final (i, m) in c.macros.indexed)
      GestureDetector(
        onLongPress: () => MacrosPage.edit(context, c, i),
        child: ActionChip(
          label: Text(m.name),
          onPressed: c.transmitting ? null : () => _macro(m),
        ),
      ),
    ActionChip(
      label: const Text('Tune'),
      onPressed: c.transmitting ? null : c.sendTone,
    ),
  ];

  Widget _cwBar() {
    final wpm = c.options['cw_wpm']!, heard = c.status.cwRxWpm;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Slower',
            onPressed: wpm <= Controller.minCwSpeed
                ? null
                : () => c.setCwSpeed(wpm - 1),
            icon: const Icon(Icons.remove),
          ),
          Flexible(child: Text('Send ${wpm.round()} WPM', maxLines: 1)),
          IconButton(
            tooltip: 'Faster',
            onPressed: wpm >= Controller.maxCwSpeed
                ? null
                : () => c.setCwSpeed(wpm + 1),
            icon: const Icon(Icons.add),
          ),
          Expanded(
            child: Text(
              heard == 0 ? 'Heard –' : 'Heard $heard',
              textAlign: TextAlign.center,
            ),
          ),
          FilterChip(
            label: const Text('Match'),
            tooltip: 'Send at the speed of the other station',
            selected: c.options['cw_match'] != 0,
            onSelected: c.setCwMatch,
          ),
        ],
      ),
    );
  }

  Widget _txBar() => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('tx'),
            controller: _tx,
            inputFormatters: const [AsciiFormatter()],
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              hintText: 'Text to transmit',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(width: 8),
        if (c.transmitting)
          FilledButton.icon(
            key: const Key('stop'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            onPressed: c.stopTransmitting,
            icon: const Icon(Icons.stop),
            label: const Text('Stop'),
          )
        else
          FilledButton.icon(
            key: const Key('send'),
            onPressed: _send,
            icon: const Icon(Icons.cell_tower),
            label: const Text('Send'),
          ),
      ],
    ),
  );
}

/// Input peak (0..1) on a scale of -60 to 0 dB; radio audio is usually far
/// below full scale and would not show on a linear one.
double levelBar(double peak) =>
    peak <= 0.001 ? 0 : 1 + 20 * math.log(peak) / math.ln10 / 60;

String describeSnr(double? snr) =>
    snr == null ? 'SNR –' : 'SNR ${snr.round()} dB';

class _Meters extends StatelessWidget {
  const _Meters({required this.controller});
  final Controller controller;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.labelSmall;
    final squelch = controller.options['squelch_on'] != 0;
    // Only these parts change many times a second.
    Widget live(Widget Function(StatusSnapshot) build) => Expanded(
      child: RepaintBoundary(
        child: ListenableBuilder(
          listenable: controller.live,
          builder: (_, _) => build(controller.status),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Column(
        children: [
          Row(
            children: [
              Text('Level ', style: small),
              live(
                (s) => LookMeter(
                  value: levelBar(s.peak),
                  color: s.peak > 0.95 ? Colors.red : Colors.green,
                ),
              ),
              const SizedBox(width: 12),
              Text('Quality ', style: small),
              live(
                (s) => LookMeter(
                  value: s.metric / 100,
                  color: Colors.amber,
                  rising: true,
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                key: const Key('auto'),
                label: const Text('Auto'),
                tooltip: 'Wait for a signal and change to its mode',
                visualDensity: VisualDensity.compact,
                showCheckmark: false,
                selected: controller.autoMode,
                onSelected: controller.setAutoMode,
              ),
              const SizedBox(width: 4),
              FilterChip(
                showCheckmark: false,
                label: const Text('SQL'),
                tooltip: 'Squelch: hide text without a signal',
                visualDensity: VisualDensity.compact,
                selected: squelch,
                onSelected: (v) =>
                    controller.setOption('squelch_on', v ? 1 : 0),
              ),
            ],
          ),
          Row(
            children: [
              live(
                (s) => Row(
                  children: [
                    Tooltip(
                      message: 'Signal-to-noise ratio in 2500 Hz',
                      child: Text(
                        describeSnr(controller.waiting ? null : s.snr),
                        style: small,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${controller.message}  ${controller.secondary}'.trim(),
                        style: small,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              // Reverse prevents most modes from decoding, so never hide it
              if (controller.options['reverse'] != 0) ...[
                FilterChip(
                  label: const Text('REV'),
                  tooltip: 'Reverse is on: tap to turn it off',
                  visualDensity: VisualDensity.compact,
                  selected: true,
                  onSelected: (_) => controller.setOption('reverse', 0),
                ),
              ],
              OnAirLamp(
                on: controller.onAir,
                onStop: controller.stopTransmitting,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shines red while transmitting; a tap then stops it. Dark while receiving.
class OnAirLamp extends StatelessWidget {
  const OnAirLamp({super.key, required this.on, required this.onStop});
  final bool on;
  final VoidCallback onStop;

  static const _lit = Color(0xffe00000);

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurface;
    final shape = BorderRadius.circular(6);
    return Semantics(
      label: on ? 'On air, tap to stop' : 'Not on air',
      button: on,
      excludeSemantics: true,
      child: Tooltip(
        message: on ? 'Stop transmitting' : 'Lights up while transmitting',
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          decoration: BoxDecoration(
            color: on
                ? _lit
                : Color.alphaBlend(
                    _lit.withValues(alpha: 0.12),
                    Theme.of(context).colorScheme.surface,
                  ),
            borderRadius: shape,
            border: Border.all(
              color: on ? const Color(0xffff8a80) : _lit.withValues(alpha: 0.3),
            ),
            boxShadow: [if (on) const BoxShadow(color: _lit, blurRadius: 12)],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              key: const Key('on air'),
              borderRadius: shape,
              onTap: on ? onStop : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 5,
                ),
                child: Text(
                  'ON AIR',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                    color: on ? Colors.white : muted.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The received and sent text, with the pictures where they came.
class _LogView extends StatelessWidget {
  const _LogView({required this.controller});
  final Controller controller;

  static const _pictureHeight = 280.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.logChanged,
    builder: (context, _) => _entries(context),
  );

  Widget _entries(BuildContext context) {
    final parts = <Widget>[];
    var texts = <LogEntry>[];
    void endText() {
      if (texts.isEmpty) return;
      parts.add(_text(context, texts));
      texts = [];
    }

    for (final e in controller.log) {
      if (e.picture == null) {
        texts.add(e);
      } else {
        endText();
        parts.add(_picture(context, e));
      }
    }
    endText();
    return SelectionArea(
      child: SingleChildScrollView(
        reverse: true, // stay at the newest text
        padding: const EdgeInsets.all(8),
        child: Align(
          alignment: Alignment.topLeft,
          child: Column(
            key: const Key('log'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: parts,
          ),
        ),
      ),
    );
  }

  Widget _text(BuildContext context, List<LogEntry> entries) {
    final scheme = Theme.of(context).colorScheme;
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontFamily: 'monospace', fontSize: 15),
        children: [
          for (final e in entries)
            TextSpan(
              text: e.text,
              style: TextStyle(
                color: switch (e.kind) {
                  TextKind.tx => scheme.error,
                  TextKind.control => scheme.tertiary,
                  _ => receivedColor(context),
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _picture(BuildContext context, LogEntry entry) {
    final scan = controller.status.txScan;
    final sending =
        entry.kind == TextKind.tx &&
        scan >= 0 &&
        identical(entry, controller.log.lastWhere((e) => e.picture != null));
    return Padding(
      key: ObjectKey(entry),
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _pictureHeight),
        child: ValueListenableBuilder(
          valueListenable: entry.picture!,
          builder: (_, p, _) => AspectRatio(
            aspectRatio: p.width / p.height,
            child: InkWell(
              onTap: () {
                if (entry.record case final record?) {
                  showPicture(context, controller, record);
                }
              },
              child: CustomPaint(
                foregroundPainter: sending ? ScanLinePainter(scan) : null,
                child: PixelView(
                  rgba: p.rgba,
                  width: p.width,
                  height: p.height,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The weather fax being received, at full width; tap to zoom.
class _FaxView extends StatelessWidget {
  const _FaxView({required this.controller});
  final Controller controller;

  Widget _image(PictureData p) => AspectRatio(
    aspectRatio: p.width / p.height,
    child: PixelView(rgba: p.rgba, width: p.width, height: p.height),
  );

  void _zoom(BuildContext context) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Weather fax')),
        body: ValueListenableBuilder(
          valueListenable: controller.picture,
          builder: (_, p, _) => InteractiveViewer(
            maxScale: 8,
            child: Center(child: p == null ? const SizedBox() : _image(p)),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: ValueListenableBuilder(
          valueListenable: controller.picture,
          builder: (_, p, _) => p == null
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Waiting for the start signal of a fax. If one is '
                      'already being sent, tap Receive now.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : SingleChildScrollView(
                  child: GestureDetector(
                    onTap: () => _zoom(context),
                    child: _image(p),
                  ),
                ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.all(8),
        child: Wrap(
          spacing: 8,
          children: [
            FilledButton(
              onPressed: () => controller.engine.fax(receive: true),
              child: const Text('Receive now'),
            ),
            OutlinedButton(
              onPressed: () => controller.engine.fax(receive: false),
              child: const Text('Stop'),
            ),
            OutlinedButton(
              onPressed: () {
                final p = controller.picture.value;
                if (p != null) controller.savePicture(p);
              },
              child: const Text('Save picture'),
            ),
            OutlinedButton(
              onPressed: controller.clearPicture,
              child: const Text('Clear'),
            ),
          ],
        ),
      ),
    ],
  );
}

/// A picture received with MFSK, THOR, IFKP or FSQ.
