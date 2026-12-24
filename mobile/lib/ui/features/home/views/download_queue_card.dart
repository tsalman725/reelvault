import 'package:flutter/material.dart';

import '../../../../domain/models/download_job.dart';
import '../view_models/home_view_model.dart';

class DownloadQueueCard extends StatelessWidget {
  const DownloadQueueCard({super.key, required this.viewModel});

  final HomeViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final jobs = viewModel.jobs;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Downloads (${jobs.length})',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
            for (final job in jobs) _buildJob(context, job),
          ],
        ),
      ),
    );
  }

  Widget _buildJob(BuildContext context, DownloadJob job) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final failed = job.status == DownloadJobStatus.failed;

    return Padding(
      key: ValueKey(job.id),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  job.metadata.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                if (job.isActive) ...[
                  LinearProgressIndicator(
                    value: job.progress,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  '${job.option.label} • ${job.statusText}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: failed
                        ? colorScheme.error
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (failed)
            IconButton(
              tooltip: 'Try again',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => viewModel.retryJob(job),
            ),
          IconButton(
            tooltip: failed ? 'Remove' : 'Cancel',
            icon: const Icon(Icons.close_rounded),
            onPressed: job.canCancel ? () => viewModel.cancelJob(job) : null,
          ),
        ],
      ),
    );
  }
}
