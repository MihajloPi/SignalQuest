// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ascii.dart';
import 'controller.dart';
import 'engine.dart';
import 'home.dart';
import 'licenses.dart';
import 'logbook.dart';
import 'look.dart';
import 'platform.dart';
import 'station_form.dart';
// Android starts stormCheck() in it; without the import it would be left out.
// ignore: unused_import
import 'storm_job.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerLicenses();
  final platform = Platform();
  final controller = Controller(
    NativeEngine(),
    platform,
    await SharedPreferences.getInstance(),
    Logbook(File('${await platform.filesDir()}/logbook.adi')),
  );
  runApp(SignalQuestApp(controller: controller));
}

class SignalQuestApp extends StatelessWidget {
  const SignalQuestApp({super.key, required this.controller});
  final Controller controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.look,
    builder: (context, look, _) => _app(look),
  );

  Widget _app(AppLook look) => MaterialApp(
    title: 'SignalQuest',
    scaffoldMessengerKey: messengerKey,
    debugShowCheckedModeBanner: false,
    theme: look.theme(Brightness.light),
    darkTheme: look.theme(Brightness.dark),
    builder: (context, child) => AnnotatedRegion(
      value: navigationBarStyle(Theme.of(context)),
      child: child!,
    ),
    home: ListenableBuilder(
      listenable: controller,
      builder: (_, _) => controller.needsSetup
          ? SetupPage(controller: controller)
          : HomePage(controller: controller),
    ),
  );
}
