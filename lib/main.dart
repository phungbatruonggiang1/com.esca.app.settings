// ESCA Settings for the DX-U2100: one place for every setting (design
// board 2). esca-appmanagerd may start it on a page: `--page=logs`.

import 'dart:io';

import 'package:flutter/material.dart';

import 'backend.dart';
import 'kit/kit.dart';
import 'settings_screen.dart';

void main(List<String> args) {
  String? page;
  for (final a in args) {
    if (a.startsWith('--page=')) page = a.substring(7);
  }
  final bus = escaBus();
  runApp(SettingsApp(
    backend: DBusSettingsBackend(bus),
    status: DBusStatusSource(client: bus),
    initial: pageFrom(page ?? Platform.environment['ESCA_PAGE']),
    tokens: tokensFor(Platform.environment['ESCA_THEME']),
  ));
}

class SettingsApp extends StatelessWidget {
  const SettingsApp({super.key, required this.backend, required this.status, this.initial, this.tokens = EscaTokens.dark, this.now});

  final SettingsBackend backend;
  final StatusSource status;
  final SettingsPage? initial;
  final EscaTokens tokens;
  final DateTime? now;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Settings',
        debugShowCheckedModeBanner: false,
        theme: escaTheme(tokens),
        home: SettingsScreen(backend: backend, status: status, initial: initial, now: now),
      );
}
