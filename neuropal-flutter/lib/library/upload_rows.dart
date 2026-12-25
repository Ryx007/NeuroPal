// Files on their way into the library, and those that didn't arrive.

import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/np_style.dart';
import '../widgets/announce.dart';
import '../widgets/np_buttons.dart';
import '../widgets/np_tick.dart';
import 'upload_controller.dart';

class UploadRows extends StatefulWidget {
  const UploadRows({super.key, required this.uploads});
  final UploadController uploads;

  @override
  State<UploadRows> createState() => _UploadRowsState();
}

class _UploadRowsState extends State<UploadRows> {
  late int _said = widget.uploads.newsId;

  @override
  void initState() {
    super.initState();
    widget.uploads.addListener(_listen);
  }

  @override
  void dispose() {
    widget.uploads.removeListener(_listen);
    super.dispose();
  }

  void _listen() {
    final u = widget.uploads;
    if (u.newsId == _said) return;
    _said = u.newsId;
    announce(u.news ?? '');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.uploads,
    builder: (context, _) {
      final s = NpStyle.of(context);
      final u = widget.uploads;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (u.preparing)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Getting the file ready…', style: s.second),
            ),
          for (final item in u.items) _row(s, u, item),
          if (u.status case final status?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(status, style: s.second),
            ),
        ],
      );
    },
  );

  Widget _row(NpStyle s, UploadController u, UploadItem item) {
    final going = item.phase == UploadPhase.uploading;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: s.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.bodyStrong,
                ),
                Text(
                  switch (item.phase) {
                    UploadPhase.uploading when item.fraction >= 1 =>
                      'Arrived, one moment…',
                    UploadPhase.uploading => 'Uploading ${item.percent}%',
                    UploadPhase.failed => item.error ?? 'It didn’t arrive.',
                    UploadPhase.cancelled => 'Stopped. Nothing was added.',
                  },
                  style: s.second,
                ),
                if (going)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: NpProgress(
                      value: item.fraction,
                      label: 'Uploading ${item.name}',
                    ),
                  ),
              ],
            ),
          ),
          if (!going && item.canRetry)
            NpIconButton(
              icon: Icons.refresh_rounded,
              semanticLabel: 'Try again: ${item.name}',
              onPressed: u.busy ? null : () => unawaited(u.retry(item.key)),
            ),
          NpIconButton(
            icon: Icons.close_rounded,
            semanticLabel: '${going ? 'Stop' : 'Forget'} ${item.name}',
            onPressed: () => going ? u.cancel(item.key) : u.dismiss(item.key),
          ),
        ],
      ),
    );
  }
}
