// S6 · AI & models, S7 · Android and S8 · System.

import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart';
import '../kit/kit.dart';
import 'common.dart';

// --- S6 · AI & models -----------------------------------------------------------

/// Which application uses a model, from its name.
String usedBy(String model) {
  final m = model.toLowerCase();
  if (m.contains('abnet') || m.contains('adas') || m.contains('lane')) return 'ADAS Perception';
  if (m.contains('anomaly') || m.contains('vqvae')) return 'Anomaly Detection';
  if (m.contains('wake') || m.contains('whisper') || m.contains('speech') || m.contains('llm')) return 'ESCA Assistant';
  return 'AI Perception';
}

String runsOn(ModelInfo m) {
  final where = m.loaded.isNotEmpty ? m.loaded : m.preferred;
  final w = where.toUpperCase();
  if (w.contains('TENSORRT') || w.contains('GPU')) return 'GPU · TensorRT';
  if (w.contains('TFLITE') || w.contains('CPU')) return 'CPU · TFLite';
  return where.isEmpty ? '—' : where;
}

(String, PillTone) modelPill(ModelInfo m) => switch (m.state) {
      'loaded' || 'ready' => ('Loaded', PillTone.ok),
      'loading' || 'building' => ('Preparing', PillTone.info),
      'failed' || 'error' => ('Failed', PillTone.critical),
      _ => ('Idle', PillTone.info),
    };

class AiPage extends StatelessWidget {
  const AiPage({super.key, required this.backend});

  final SettingsBackend backend;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return PageData<AiSummary>(
      backend: backend,
      load: backend.ai,
      builder: (context, ai, reload) {
        Widget cell(String s, {double w = 0, bool bold = false, Color? color}) {
          final text = Text(s,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, fontWeight: bold ? FontWeight.w600 : FontWeight.w400, color: color));
          return w == 0 ? Expanded(child: text) : SizedBox(width: w, child: text);
        }

        final idle = ai.models.where((m) => m.state == 'loaded').toList();
        return ListView(padding: EdgeInsets.zero, children: [
          const PageTitle('AI & models'),
          EscaCard(
            child: Column(children: [
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: t.line))),
                child: Row(children: [
                  cell('Model', color: t.muted),
                  cell('Used by', w: 200, color: t.muted),
                  cell('Runs on', w: 190, color: t.muted),
                  cell('Size', w: 90, color: t.muted),
                  SizedBox(width: 110, child: Text('State', style: TextStyle(fontSize: 14, color: t.muted))),
                ]),
              ),
              for (var i = 0; i < ai.models.length; i++)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
                  decoration: BoxDecoration(border: i == ai.models.length - 1 && ai.aiServer == null ? null : Border(bottom: BorderSide(color: t.line))),
                  child: Row(children: [
                    cell(ai.models[i].name, bold: true),
                    cell(usedBy(ai.models[i].name), w: 200),
                    cell(runsOn(ai.models[i]), w: 190),
                    cell(ai.models[i].bytes == 0 ? '—' : bytesText(ai.models[i].bytes), w: 90),
                    SizedBox(
                        width: 110,
                        child: Align(
                            alignment: Alignment.centerLeft,
                            child: EscaPill(modelPill(ai.models[i]).$1, tone: modelPill(ai.models[i]).$2))),
                  ]),
                ),
              if (ai.aiServer != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
                  child: Row(children: [
                    cell('anomaly / speech', bold: true),
                    cell('Anomaly · Assistant', w: 200),
                    cell('AI server on the board', w: 190),
                    cell('—', w: 90),
                    SizedBox(width: 110, child: Align(alignment: Alignment.centerLeft, child: EscaPill(ai.aiServer!, tone: PillTone.info))),
                  ]),
                ),
              if (ai.models.isEmpty && ai.aiServer == null)
                const Padding(padding: EdgeInsets.all(12), child: EscaNote('No model registered with esca-inferenced', size: 14)),
            ]),
          ),
          const SizedBox(height: 16),
          Grid(children: [
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const EscaCardTitle('GPU'),
                EscaNote(
                    ai.tensorrt == null
                        ? 'TensorRT is not available; models run on the CPU'
                        : 'Orin Nano · TensorRT ${ai.tensorrt}${ai.gpuGrantedPct == null ? '' : ' · ${ai.gpuGrantedPct} % of the GPU granted'}',
                    size: 14),
              ]),
            ),
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const EscaCardTitle('Other ESCA boards'),
                EscaNote(
                    ai.boards == 0 ? 'None found on the network' : '${ai.boards} found on the network · ${ai.offload} accept offloaded work',
                    size: 14),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            EscaButton('Check for model updates',
                onPressed: () => unawaited(escaAct(context, backend.refreshModels, done: 'Models rescanned').then((_) => reload()))),
            const SizedBox(width: 10),
            EscaButton('Unload idle models',
                ghost: true,
                onPressed: idle.isEmpty
                    ? null
                    : () => unawaited(escaAct(context, () async {
                          for (final m in idle) {
                            await backend.unloadModel(m.name);
                          }
                        }).then((_) => reload()))),
          ]),
        ]);
      },
    );
  }
}

// --- S7 · Android ---------------------------------------------------------------

String androidState(AndroidInfo a) => switch (a.state) {
      'ready' => 'Running',
      'starting' || 'booting' => 'Starting',
      'stopping' => 'Stopping',
      'stopped' => 'Stopped',
      'degraded' => 'Running · degraded',
      'failed' => 'Failed',
      _ => 'Not installed',
    };

class AndroidPage extends StatelessWidget {
  const AndroidPage({super.key, required this.backend});

  final SettingsBackend backend;

  Future<(AndroidInfo, Map<String, Object?>)> _load() async => (await backend.android(), await backend.preferences());

  @override
  Widget build(BuildContext context) {
    return PageData<(AndroidInfo, Map<String, Object?>)>(
      backend: backend,
      load: _load,
      builder: (context, data, reload) {
        final (a, prefs) = data;
        final running = a.state == 'ready' || a.state == 'degraded';
        final tone = running ? PillTone.ok : (a.state == 'failed' ? PillTone.critical : PillTone.info);
        const apps = {
          'com.google.android.apps.maps': ('Google Maps', 'location needs GPS'),
          'com.android.vending': ('Play Store', 'installs more apps'),
          'com.google.android.googlequicksearchbox': ('Google', 'search'),
        };
        return ListView(padding: EdgeInsets.zero, children: [
          PageTitle('Android', trailing: [EscaPill(androidState(a), tone: tone)]),
          Grid(columns: 3, gap: 14, children: [
            const EscaStat(label: 'LineageOS 20', value: 'Android 13', caption: 'with Google apps', size: 20),
            const EscaStat(label: 'Graphics', value: 'CPU rendering', caption: 'No Android GPU driver for Orin', size: 20),
            EscaStat(
                label: 'Memory',
                value: a.rssMb == null ? '—' : '${(a.rssMb! / 1024).toStringAsFixed(1)} GB',
                caption: 'limit 3 GB',
                size: 20),
          ]),
          const SizedBox(height: 16),
          EscaCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const EscaCardTitle('Apps'),
              for (final (i, e) in apps.entries.indexed)
                EscaRow(
                  label: e.value.$1,
                  value: a.packages.any((p) => p.$1 == e.key) || !running ? e.value.$2 : 'not installed',
                  last: i == apps.length - 1,
                ),
            ]),
          ),
          const SizedBox(height: 16),
          EscaCard(
            child: Column(children: [
              const EscaRow(label: 'Stops when the board reduces load (L2)', value: 'always'),
              EscaRow(
                label: 'Stop Android after 30 min unused',
                trailing: EscaSwitch(
                    value: prefs['android.idle_stop'] != false,
                    onChanged: (v) => unawaited(escaAct(context, () => backend.setPreference('android.idle_stop', v)).then((_) => reload()))),
              ),
              EscaRow(
                label: 'Start Android at boot',
                last: true,
                trailing: EscaSwitch(
                    value: prefs['android.autostart'] == true,
                    onChanged: (v) => unawaited(escaAct(context, () => backend.setPreference('android.autostart', v)).then((_) => reload()))),
              ),
            ]),
          ),
          const SizedBox(height: 16),
          Row(children: [
            EscaButton('Restart Android',
                ghost: true,
                onPressed: () => unawaited(escaAct(context, () async {
                      await backend.androidStop();
                      await backend.androidStart();
                    }).then((_) => reload()))),
            const SizedBox(width: 10),
            if (running)
              EscaButton('Stop', ghost: true, onPressed: () => unawaited(escaAct(context, backend.androidStop).then((_) => reload())))
            else
              EscaButton('Start', ghost: true, onPressed: () => unawaited(escaAct(context, backend.androidStart).then((_) => reload()))),
            const SizedBox(width: 16),
            if (a.reason.isNotEmpty) Expanded(child: EscaNote(a.reason)),
          ]),
        ]);
      },
    );
  }
}

// --- S8 · System ----------------------------------------------------------------

class SystemPage extends StatelessWidget {
  const SystemPage({super.key, required this.backend, this.now});

  final SettingsBackend backend;
  final DateTime? now;

  Future<(SystemInfo, Map<String, Object?>)> _load() async => (await backend.system(), await backend.preferences());

  @override
  Widget build(BuildContext context) {
    return PageData<(SystemInfo, Map<String, Object?>)>(
      backend: backend,
      load: _load,
      builder: (context, data, reload) {
        final (s, prefs) = data;
        final time = now ?? s.time ?? DateTime.now();
        final theme = prefs['ui.theme'] == 'light' ? 'light' : 'dark';
        return ListView(padding: EdgeInsets.zero, children: [
          const PageTitle('System'),
          Grid(children: [
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const EscaCardTitle('Date & time'),
                InfoRow('Time', '${hhmm(time)} · ${s.synced ? 'synced' : 'not synced'}'),
                InfoRow('Time zone', s.timezone.isEmpty ? '—' : s.timezone),
                InfoRow('Source', s.ntp ? 'NTP · RTC kept' : 'RTC only', last: true,
                    trailing: Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: EscaSwitch(
                            value: s.ntp,
                            onChanged: (v) => unawaited(escaAct(context, () => backend.setNtp(v)).then((_) => reload()))))),
              ]),
            ),
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const EscaCardTitle('Display & language'),
                const InfoRow('Language', 'English'),
                InfoRow('Brightness', '${prefs['ui.brightness'] ?? 80} %'),
                InfoRow('Theme', '', last: true,
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      EscaTag('Dark', on: theme == 'dark',
                          onTap: () => unawaited(escaAct(context, () => backend.setPreference('ui.theme', 'dark')).then((_) => reload()))),
                      const SizedBox(width: 8),
                      EscaTag('Light', on: theme == 'light',
                          onTap: () => unawaited(escaAct(context, () => backend.setPreference('ui.theme', 'light')).then((_) => reload()))),
                    ])),
              ]),
            ),
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const EscaCardTitle('About'),
                InfoRow('Board', s.board.isEmpty ? 'DX-U2100' : s.board),
                InfoRow('Module', s.module.isEmpty ? '—' : s.module),
                InfoRow('ESCA', s.version.isEmpty ? '—' : s.version),
                InfoRow('L4T', [s.l4t, if (s.kernel.isNotEmpty) 'kernel ${s.kernel}'].where((x) => x.isNotEmpty).join(' · '), last: true),
              ]),
            ),
            EscaCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const EscaCardTitle('Name'),
                InfoRow('Host name', s.hostname.isEmpty ? '—' : s.hostname),
                InfoRow('Shown on Home', '${prefs['board.name'] ?? 'DX-U2100'}', last: true),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            EscaButton('Restart', ghost: true, onPressed: () => unawaited(escaAct(context, backend.restart))),
          ]),
        ]);
      },
    );
  }
}
