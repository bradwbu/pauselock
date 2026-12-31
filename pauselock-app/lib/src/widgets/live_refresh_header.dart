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
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          const Icon(Icons.cloud_done, color: AppTheme.successColor, size: 16),
          const SizedBox(width: 6),
          Expanded(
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
          TextButton.icon(
            onPressed: widget.isRefreshing ? null : widget.onRefresh,
            icon: widget.isRefreshing
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh, size: 16),
            label: Text(widget.isRefreshing ? 'Refreshing…' : 'Refresh live data'),
          ),
        ],
      ),
    );
  }
}
