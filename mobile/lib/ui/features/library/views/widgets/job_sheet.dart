import 'package:flutter/material.dart';

import '../../../../../domain/models/download_job.dart';
import '../../../../core/theme/app_theme.dart';
import '../../view_models/library_view_model.dart';

/// Shows how one download is going, and lets the user stop or retry it.
class JobSheet extends StatelessWidget {
  const JobSheet({super.key, required this.viewModel, required this.job});

  final LibraryViewModel viewModel;
  final DownloadJob job;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 22, 16, 16),
        child: ListenableBuilder(
          listenable: viewModel,
          builder: (context, _) {
            final failed = job.status == DownloadJobStatus.failed;
            final isGone = !viewModel.jobs.contains(job);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  job.metadata.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isGone ? 'Done' : job.statusText,
                  style: TextStyle(
                    fontSize: 15,
                    color: failed ? colors.danger : colors.mutedInk,
                  ),
                ),
                const SizedBox(height: 18),
                if (!failed && !isGone) ...[
                  LinearProgressIndicator(
                    value: job.isActive ? job.progress : 0,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(3),
                    color: colors.accent,
                    backgroundColor: colors.soft,
                  ),
                  const SizedBox(height: 18),
                ],
                if (failed) ...[
                  FilledButton(
                    onPressed: () => viewModel.retryJob(job),
                    child: const Text('Try again'),
                  ),
                  const SizedBox(height: 10),
                ],
                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    if (!isGone) viewModel.cancelJob(job);
                  },
                  child: Text(
                    isGone
                        ? 'Close'
                        : failed
                            ? 'Remove'
                            : 'Cancel download',
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
