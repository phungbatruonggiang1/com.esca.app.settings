// Settings (design board 2): the overview of every category (S0) and, once
// one is chosen, its page beside the rail (S1–S8).

import 'dart:async';

import 'package:flutter/material.dart';

import 'backend.dart';
import 'kit/kit.dart';
import 'pages/ai_android_system.dart';
import 'pages/bluetooth.dart';
import 'pages/cloud_power_log.dart';
import 'pages/network.dart';

enum SettingsPage { network, bluetooth, cloud, power, log, ai, android, system }

const pageTitles = {
  SettingsPage.network: 'Network',
  SettingsPage.bluetooth: 'Bluetooth & BLE',
  SettingsPage.cloud: 'Cloud & updates',
  SettingsPage.power: 'Power & thermal',
  SettingsPage.log: 'Log',
  SettingsPage.ai: 'AI & models',
  SettingsPage.android: 'Android',
  SettingsPage.system: 'System',
};

/// Words that find each page from the search field.
const pageWords = {
  SettingsPage.network: 'network ethernet lan ip address dhcp static gateway lte modem uplink',
  SettingsPage.bluetooth: 'bluetooth ble pair sensor dongle phone',
  SettingsPage.cloud: 'cloud update register mqtt ota version',
  SettingsPage.power: 'power thermal temperature mode watt junction level',
  SettingsPage.log: 'log events faults refused export',
  SettingsPage.ai: 'ai model gpu tensorrt inference',
  SettingsPage.android: 'android maps play store google waydroid',
  SettingsPage.system: 'system time zone language brightness theme about restart',
};

SettingsPage? pageFrom(String? name) => switch (name) {
      'network' => SettingsPage.network,
      'bluetooth' || 'ble' => SettingsPage.bluetooth,
      'cloud' || 'updates' => SettingsPage.cloud,
      'power' || 'thermal' => SettingsPage.power,
      'log' || 'logs' => SettingsPage.log,
      'ai' || 'models' => SettingsPage.ai,
      'android' => SettingsPage.android,
      'system' => SettingsPage.system,
      _ => null,
    };

/// One line under each category on the overview, from the services.
@immutable
class Overview {
  const Overview({this.lines = const {}, this.version});

  final Map<SettingsPage, String> lines;
  final String? version;
}

Future<Overview> loadOverview(SettingsBackend b) async {
  final lines = <SettingsPage, String>{};
  Future<void> line(SettingsPage p, Future<String> Function() f) async {
    try {
      lines[p] = await f();
    } catch (_) {}
  }

  String? version;
  await Future.wait([
    line(SettingsPage.network, () async {
      final ports = await b.lanPorts();
      final up = ports.where((p) => p.carrier).length;
      final modem = await b.modem();
      return '${ports.length} × Ethernet · $up connected${modem?['present'] == true ? ' · LTE' : ''}';
    }),
    line(SettingsPage.bluetooth, () async {
      final a = await b.adapter();
      if (!a.present) return 'No adapter';
      final paired = (await b.bleDevices()).where((d) => d.paired).length;
      return paired == 0 ? 'Pair BLE sensors' : '$paired paired';
    }),
    line(SettingsPage.cloud, () async {
      final c = await b.cloud();
      version = (await b.system()).version;
      final state = c == null ? 'Not running' : (c.connected ? 'Connected' : (c.registered ? 'Offline' : 'Not registered'));
      return version == null || version!.isEmpty ? state : '$state · $version';
    }),
    line(SettingsPage.power, () async {
      final h = await b.health();
      final mode = await b.powerMode();
      final l = await b.level();
      return [
        if (mode != null) mode,
        if (h['tj_c'] != null) '${h['tj_c']!.round()} °C',
        if (l != null) 'L${l.level}',
      ].join(' · ');
    }),
    line(SettingsPage.log, () async {
      final today = (await b.log(span: const Duration(hours: 24))).length;
      return today == 1 ? '1 event today' : '$today events today';
    }),
    line(SettingsPage.ai, () async {
      final ai = await b.ai();
      return '${ai.models.length} models · ${ai.tensorrt == null ? 'CPU' : 'GPU'}';
    }),
    line(SettingsPage.android, () async => androidState(await b.android())),
  ]);
  lines[SettingsPage.system] = 'Time · language · about';
  return Overview(lines: lines, version: version);
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.backend, required this.status, this.initial, this.now});

  final SettingsBackend backend;
  final StatusSource status;
  final SettingsPage? initial;
  final DateTime? now;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SettingsPage? _page = widget.initial;
  Overview _overview = const Overview();
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(loadOverview(widget.backend).then((o) {
      if (mounted) setState(() => _overview = o);
    }));
  }

  Widget _pageBody(SettingsPage p) => switch (p) {
        SettingsPage.network => NetworkPage(backend: widget.backend),
        SettingsPage.bluetooth => BluetoothPage(backend: widget.backend),
        SettingsPage.cloud => CloudPage(backend: widget.backend, version: _overview.version),
        SettingsPage.power => PowerPage(backend: widget.backend),
        SettingsPage.log => LogPage(backend: widget.backend),
        SettingsPage.ai => AiPage(backend: widget.backend),
        SettingsPage.android => AndroidPage(backend: widget.backend),
        SettingsPage.system => SystemPage(backend: widget.backend, now: widget.now),
      };

  @override
  Widget build(BuildContext context) {
    final page = _page;
    return Scaffold(
      body: EscaAppFrame(
        app: 'Settings',
        status: widget.status,
        now: widget.now,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 150),
          child: page == null
              ? KeyedSubtree(key: const ValueKey('overview'), child: _overviewBody(context))
              : Row(key: const ValueKey('pages'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  EscaRail(
                    title: 'Settings',
                    items: [for (final p in SettingsPage.values) pageTitles[p]!],
                    selected: page.index,
                    onSelect: (i) => setState(() => _page = SettingsPage.values[i]),
                    footer: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => setState(() => _page = null),
                        child: Text('‹ All settings', style: TextStyle(color: EscaTokens.of(context).blue2)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
                      child: KeyedSubtree(key: ValueKey('page-$page'), child: _pageBody(page)),
                    ),
                  ),
                ]),
        ),
      ),
    );
  }

  Widget _overviewBody(BuildContext context) {
    final t = EscaTokens.of(context);
    final q = _query.trim().toLowerCase();
    final pages = SettingsPage.values
        .where((p) => q.isEmpty || pageTitles[p]!.toLowerCase().contains(q) || pageWords[p]!.contains(q))
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Text('Settings', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const Spacer(),
          SizedBox(
            width: 360,
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                hintText: 'Search settings',
                hintStyle: TextStyle(color: t.muted),
                prefixIcon: Icon(Icons.search, color: t.muted),
                filled: true,
                fillColor: t.card,
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: t.line2)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: t.line2)),
              ),
            ),
          ),
        ]),
        const SizedBox(height: 20),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: 2.7,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final p in pages)
              Material(
                color: t.card,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: t.line)),
                child: InkWell(
                  onTap: () => setState(() => _page = p),
                  borderRadius: BorderRadius.circular(14),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(pageTitles[p]!, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      Text(_overview.lines[p] ?? '…',
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: t.muted)),
                    ]),
                  ),
                ),
              ),
          ],
        ),
        if (pages.isEmpty) const Padding(padding: EdgeInsets.all(20), child: EscaNote('No setting matches', size: 15)),
      ]),
    );
  }
}
