// S3 · Cloud & updates, S4 · Power & thermal and S5 · Log.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../backend.dart';
import '../kit/kit.dart';
import 'common.dart';

// --- S3 · Cloud & updates -------------------------------------------------------

class CloudPage extends StatelessWidget {
  const CloudPage({super.key, required this.backend, this.version});

  final SettingsBackend backend;

  /// The installed image version.
  final String? version;

  Future<(CloudStatus?, List<LogEntry>)> _load() async {
    List<LogEntry> updates;
    try {
      updates = await backend.log(kind: 'update', span: const Duration(days: 90), limit: 20);
    } catch (_) {
      updates = const [];
    }
    return (await backend.cloud(), updates);
  }

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return PageData<(CloudStatus?, List<LogEntry>)>(
      backend: backend,
      load: _load,
      builder: (context, data, reload) {
        final (c, updates) = data;
        final pill = c == null
            ? const EscaPill('Client not running', tone: PillTone.warn)
            : c.connected
                ? const EscaPill('Connected')
                : c.registered
                    ? const EscaPill('Offline', tone: PillTone.warn)
                    : const EscaPill('Not registered', tone: PillTone.info);
        return ListView(padding: EdgeInsets.zero, children: [
          const PageTitle('Cloud & updates'),
          Grid(children: [
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                EscaCardTitle('Cloud connection', trailing: pill),
                InfoRow('Device ID', c?.deviceId.isNotEmpty == true ? c!.deviceId : '—'),
                InfoRow('Phase', c?.phase ?? '—'),
                InfoRow('Queued offline', '${c?.queued ?? 0} messages'),
                InfoRow('Last error', (c?.lastError ?? '').isEmpty ? 'none' : c!.lastError, last: true),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: EscaButton(c?.registered == true ? 'Re-register device' : 'Register device',
                      ghost: true,
                      onPressed: c == null
                          ? null
                          : () async {
                              if (c.registered) await escaAct(context, backend.forgetCloud);
                              if (context.mounted) {
                                await escaAct(context, backend.startOnboarding, done: 'Waiting for the ESCA phone app');
                              }
                              await reload();
                            }),
                ),
              ]),
            ),
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const EscaCardTitle('Register with the phone app'),
                Text(
                    'Open the ESCA phone app next to the board and choose Add board. It finds this board over Bluetooth while registration is open (10 minutes).',
                    style: TextStyle(fontSize: 14, color: t.text2, height: 1.45)),
                const SizedBox(height: 14),
                if (c?.phase == 'onboarding')
                  const Row(children: [EscaSpinner(size: 16, stroke: 2), SizedBox(width: 10), Text('Registration open…')])
                else
                  EscaNote(c?.registered == true ? 'Registered as ${c!.deviceId}' : 'Not registered yet', size: 14),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          EscaCard(
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('ESCA ${version ?? '—'}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const EscaNote(
                      'Updates come from the cloud and install to the spare slot, switching on restart. They are allowed only parked and at L0.',
                      size: 14),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('History'),
              if (updates.isEmpty) const EscaNote('No update recorded in the last 90 days', size: 14),
              for (var i = 0; i < updates.length; i++)
                EscaRow(
                  label: _updateTitle(updates[i]),
                  value: '${dayMonth(updates[i].time)} · ${_updateResult(updates[i])}',
                  last: i == updates.length - 1,
                ),
            ]),
          ),
        ]);
      },
    );
  }

  static String _updateTitle(LogEntry e) {
    final d = e.data;
    if (d is Map) return '${d['version'] ?? d['name'] ?? 'update'}${d['type'] == null ? '' : ' · ${d['type']}'}';
    return '$d';
  }

  static String _updateResult(LogEntry e) {
    final d = e.data;
    if (d is Map && d['result'] != null) return '${d['result']}';
    return 'OK';
  }
}

// --- S4 · Power & thermal -------------------------------------------------------

@immutable
class PowerData {
  const PowerData({required this.health, this.level, this.modes = const [], this.mode, this.tj = const [], this.power = const []});

  final Map<String, double> health;
  final GuardLevel? level;
  final List<String> modes;
  final String? mode;
  final List<Sample> tj, power;
}

class PowerPage extends StatelessWidget {
  const PowerPage({super.key, required this.backend, this.poll = const Duration(seconds: 5)});

  final SettingsBackend backend;
  final Duration? poll;

  Future<PowerData> _load() async => PowerData(
        health: await backend.health(),
        level: await backend.level(),
        modes: await backend.powerModes(),
        mode: await backend.powerMode(),
        tj: await backend.history('tj_c', const Duration(hours: 24)),
        power: await backend.history('vdd_in_mw', const Duration(hours: 24)),
      );

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return PageData<PowerData>(
      backend: backend,
      load: _load,
      poll: poll,
      builder: (context, d, reload) {
        final h = d.health;
        String f(String k, String unit, {int digits = 0, double scale = 1}) =>
            h[k] == null ? '—' : '${(h[k]! * scale).toStringAsFixed(digits)}$unit';
        final level = d.level;
        final t0 = d.tj.isEmpty ? null : d.tj.first.$1;
        List<(double, double)> pts(List<Sample> s, [double scale = 1]) =>
            [for (final p in s) (p.$1.difference(t0!).inSeconds / 3600, p.$2 * scale)];
        return ListView(padding: EdgeInsets.zero, children: [
          PageTitle('Power & thermal', trailing: [
            if (level != null)
              EscaPill('Protection L${level.level} · ${level.name}',
                  tone: switch (level.level) { 0 => PillTone.ok, 1 => PillTone.warn, _ => PillTone.critical }),
          ]),
          Grid(columns: 4, gap: 14, children: [
            EscaStat(label: 'Junction', value: f('tj_c', ' °C'), caption: 'limit 95 °C',
                tone: (h['tj_c'] ?? 0) >= 88 ? PillTone.critical : ((h['tj_c'] ?? 0) >= 80 ? PillTone.warn : null)),
            EscaStat(label: 'Board power', value: f('vdd_in_mw', ' W', digits: 1, scale: 1 / 1000),
                caption: d.mode == null ? 'mode unknown' : 'mode ${d.mode}'),
            EscaStat(label: 'CPU · GPU', value: '${f('cpu_load_pct', '')} · ${f('gpu_load_pct', ' %')}', caption: 'load'),
            EscaStat(
                label: 'Memory',
                value: h['mem_free_mb'] == null ? '—' : '${(h['mem_free_mb']! / 1024).toStringAsFixed(1)} GB',
                caption: h['mem_total_mb'] == null ? 'free' : 'free of ${(h['mem_total_mb']! / 1024).toStringAsFixed(1)} GB'),
          ]),
          const SizedBox(height: 16),
          EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Last 24 hours', trailing: EscaNote('junction °C · power W')),
              if (d.tj.isEmpty)
                const SizedBox(height: 120, child: Center(child: EscaNote('No history yet', size: 14)))
              else
                Stack(children: [
                  EscaLineChart(points: pts(d.tj), threshold: 88, height: 150, color: t.indicatorWarn),
                  if (d.power.isNotEmpty) EscaLineChart(points: pts(d.power, 1 / 1000), height: 150, color: t.primary),
                ]),
            ]),
          ),
          const SizedBox(height: 16),
          EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Power mode'),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final m in d.modes)
                  EscaButton(m,
                      ghost: m != d.mode,
                      // The current mode stays drawn as chosen; pressing it again does nothing.
                      onPressed: m == d.mode
                          ? () {}
                          : () => unawaited(escaAct(context, () => backend.setPowerMode(m), done: 'Power mode $m').then((_) => reload()))),
                if (d.modes.isEmpty) const EscaNote('esca-powerd is not running', size: 14),
              ]),
              const SizedBox(height: 10),
              const EscaNote('ESCA lowers the mode by itself at L2 and restores it after 5 minutes below 80 °C'),
            ]),
          ),
        ]);
      },
    );
  }
}

// --- S5 · Log ---------------------------------------------------------------------

enum LogFilter { all, protection, refused, faults, updates }

bool logMatches(LogEntry e, LogFilter f) => switch (f) {
      LogFilter.all => true,
      LogFilter.protection => e.kind == 'level' || e.kind.startsWith('level'),
      LogFilter.refused => e.kind == 'deny' || e.kind == 'refused',
      LogFilter.faults => e.kind == 'fault' || e.kind == 'crash' || e.kind.contains('fail') || e.kind == 'error',
      LogFilter.updates => e.kind == 'update',
    };

(String, PillTone) logPill(LogEntry e) {
  if (e.kind == 'deny' || e.kind == 'refused') return ('Refused', PillTone.critical);
  if (e.kind == 'confirm') return ('Asked', PillTone.info);
  if (e.kind.startsWith('level')) {
    final d = e.data;
    final l = d is Map ? asInt(d['level']) ?? 0 : 0;
    return ('L$l', l >= 2 ? PillTone.warn : (l == 1 ? PillTone.warn : PillTone.ok));
  }
  if (e.kind == 'fault' || e.kind == 'crash' || e.kind.contains('fail') || e.kind == 'error') return ('Fault', PillTone.critical);
  if (e.kind == 'boot') return ('Boot', PillTone.ok);
  if (e.kind == 'update') return ('Update', PillTone.info);
  return (e.kind.isEmpty ? 'Event' : '${e.kind[0].toUpperCase()}${e.kind.substring(1)}', PillTone.info);
}

String logText(LogEntry e) {
  final d = e.data;
  if (d is Map) {
    if (e.kind == 'level') {
      final l = asInt(d['level']) ?? 0;
      final why = (d['reasons'] as List? ?? const []).map((r) => reasonText('$r')).join(', ');
      return '${GuardLevel(l).name}${why.isEmpty ? '' : ' · $why'}';
    }
    if (e.kind == 'event-start') return 'Abnormal sound · score ${d['score'] ?? ''}'.trim();
    if (e.kind == 'event-end') return 'Sound back to normal';
    if (e.kind == 'write') return '${d['op'] ?? 'write'} ${d['port'] ?? d['target'] ?? ''}'.trim();
    if (e.kind == 'deny') return '${d['action'] ?? ''} ${d['target'] ?? ''} · ${d['reason'] ?? ''}'.trim();
    for (final k in ['message', 'text', 'reason', 'summary']) {
      if (d[k] is String && (d[k] as String).isNotEmpty) return d[k] as String;
    }
    return d.entries.take(3).map((x) => '${x.key} ${x.value}').join(' · ');
  }
  return d == null ? '' : '$d';
}

class LogPage extends StatefulWidget {
  const LogPage({super.key, required this.backend});

  final SettingsBackend backend;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  LogFilter _filter = LogFilter.all;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return PageData<List<LogEntry>>(
      backend: widget.backend,
      load: () => widget.backend.log(),
      builder: (context, all, reload) {
        final shown = all.where((e) => logMatches(e, _filter)).toList();
        const labels = {
          LogFilter.all: 'All',
          LogFilter.protection: 'Protection',
          LogFilter.refused: 'Refused commands',
          LogFilter.faults: 'Faults',
          LogFilter.updates: 'Updates',
        };
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          PageTitle('Log', trailing: [
            const Spacer(),
            EscaButton('Export', ghost: true,
                onPressed: () => unawaited(escaAct(context, () async {
                      final path = await widget.backend.exportLog('usb');
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Saved to $path')));
                      }
                    }))),
          ]),
          Row(children: [
            for (final f in LogFilter.values) ...[
              EscaTag(labels[f]!, on: f == _filter, onTap: () => setState(() => _filter = f)),
              const SizedBox(width: 8),
            ],
            const Spacer(),
            const EscaNote('Last 7 days'),
          ]),
          const SizedBox(height: 14),
          Expanded(
            child: EscaCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: shown.isEmpty
                  ? const Center(child: EscaNote('Nothing logged', size: 14))
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final e = shown[i];
                        final (label, tone) = logPill(e);
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(border: i == shown.length - 1 ? null : Border(bottom: BorderSide(color: t.line))),
                          child: Row(children: [
                            SizedBox(width: 56, child: Text(hhmm(e.time), style: TextStyle(fontSize: 13, color: t.muted))),
                            SizedBox(width: 92, child: Align(alignment: Alignment.centerLeft, child: EscaPill(label, tone: tone))),
                            Expanded(child: Text(logText(e), style: const TextStyle(fontSize: 14), overflow: TextOverflow.ellipsis)),
                            const SizedBox(width: 12),
                            Text(e.source, style: TextStyle(fontSize: 13, color: t.muted)),
                          ]),
                        );
                      },
                    ),
            ),
          ),
        ]);
      },
    );
  }
}

/// The tallest of a list, for chart scales.
double maxOf(Iterable<double> v) => v.isEmpty ? 0 : v.reduce(math.max);
