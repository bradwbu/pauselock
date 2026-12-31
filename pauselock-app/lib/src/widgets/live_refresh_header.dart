import 'dart:async';

import 'package:flutter/material.dart';
import 'package:pauselock_app/src/theme/app_theme.dart';
import 'package:pauselock_app/src/utils/formatters.dart';

class LiveRefreshHeader extends StatefulWidget {
  final DateTime? refreshedAt;
  final bool isRefreshing;
  final VoidCallback onRefresh;

  const LiveRefreshHeader({
    super.key,
    required this.refreshedAt,
    required this.isRefreshing,
    required this.onRefresh,
  });

  @override
  State<LiveRefreshHeader> createState() => _LiveRefreshHeaderState();
}

class _LiveRefreshHeaderState extends State<LiveRefreshHeader> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.cloud_done, color: AppTheme.successColor, size: 16),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            widget.refreshedAt == null
                ? 'Live data from deadlock-api.com'
                : 'Live data refreshed ${formatTimeAgo(widget.refreshedAt!)}',
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 12,
            ),
          ),
        ),
      ],
    );
    final action = TextButton.icon(
      onPressed: widget.isRefreshing ? null : widget.onRefresh,
      icon: widget.isRefreshing
          ? const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh, size: 16),
      label: Text(widget.isRefreshing ? 'Refreshing…' : 'Refresh live data'),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 400) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [status, action],
            );
          }
          return Row(
            children: [Expanded(child: status), action],
          );
        },
      ),
    );
  }
}
