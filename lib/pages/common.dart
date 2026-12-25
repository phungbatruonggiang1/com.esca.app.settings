// What every Settings page shares: loading its data from the services,
// reloading when they say something changed, and the page heading.

import 'dart:async';

import 'package:flutter/material.dart';

import '../backend.dart';
import '../kit/kit.dart';

/// Loads [load] on start and whenever the backend reports a change, and
/// builds [builder] with the result. A skeleton shows while the first load
/// runs; a failure is said in the service's words.
class PageData<T> extends StatefulWidget {
  const PageData({super.key, required this.backend, required this.load, required this.builder, this.poll});

  final SettingsBackend backend;
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;

  /// Also reload this often (live readings).
  final Duration? poll;

  @override
  State<PageData<T>> createState() => _PageDataState<T>();
}

class _PageDataState<T> extends State<PageData<T>> {
  T? _data;
  Object? _error;
  bool _loaded = false;
  StreamSubscription<void>? _sub;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _reload();
    _sub = widget.backend.changed.listen((_) => _reload(), onError: (_) {});
    if (widget.poll != null) _timer = Timer.periodic(widget.poll!, (_) => _reload());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _reload() async {
    try {
      final d = await widget.load();
      if (!mounted) return;
      setState(() {
        _data = d;
        _error = null;
        _loaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e;
        _loaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EscaSkeleton(height: 30, width: 240),
        SizedBox(height: 16),
        EscaSkeleton(height: 120),
        SizedBox(height: 16),
        EscaSkeleton(height: 120),
      ]);
    }
    if (_data == null) {
      return Center(child: EscaNote('Not available: $_error', size: 15));
    }
    return widget.builder(context, _data as T, _reload);
  }
}

/// `.h`: the page title, with anything to its right.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.trailing = const []});

  final String title;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(children: [
          Text(title, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          const SizedBox(width: 14),
          ...trailing,
        ]),
      );
}

/// A row of a card: a muted label and its value (`.li` > `.s` + value).
class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key, this.last = false, this.trailing});

  final String label;
  final String value;
  final bool last;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = EscaTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 2),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: t.line))),
      child: Row(children: [
        Text(label, style: TextStyle(fontSize: 14, color: t.muted)),
        const Spacer(),
        if (value.isNotEmpty) Text(value, style: const TextStyle(fontSize: 14)),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// Two cards side by side, as `.g2`.
class Grid extends StatelessWidget {
  const Grid({super.key, required this.children, this.columns = 2, this.gap = 16});

  final List<Widget> children;
  final int columns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += columns) {
      final cells = <Widget>[];
      for (var j = 0; j < columns; j++) {
        if (j > 0) cells.add(SizedBox(width: gap));
        cells.add(Expanded(child: i + j < children.length ? children[i + j] : const SizedBox()));
      }
      if (rows.isNotEmpty) rows.add(SizedBox(height: gap));
      rows.add(IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: cells)));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

String hhmm(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String dayMonth(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${months[d.month - 1]}';
}

String bytesText(int b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).round()} MB';
  return '${(b / 1024).round()} KB';
}
