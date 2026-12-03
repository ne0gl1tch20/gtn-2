import 'package:material_ui/material_ui.dart';

class FirstLaunchWelcomePage extends StatelessWidget {
  const FirstLaunchWelcomePage({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF171A3D), Color(0xFF30256B), Color(0xFF102A3A)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      width: 76,
                      height: 76,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(26),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: const Icon(
                        Icons.tag_rounded,
                        color: Colors.white,
                        size: 42,
                      ),
                    ),
                    const SizedBox(height: 30),
                    Text(
                      'WELCOME TO',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: const Color(0xFFB8B7FF),
                        letterSpacing: 3,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'GTN2',
                      style: theme.textTheme.displayLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -2,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'A fresh number-guessing game. Make smart guesses, earn Money, unlock upgrades and build your momentum.',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white70,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 34),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.tertiary,
                        foregroundColor: scheme.onTertiary,
                        padding: const EdgeInsets.symmetric(vertical: 19),
                      ),
                      onPressed: onContinue,
                      child: const Text('GET STARTED'),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Your progress stays on this device. No account required.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ResourceDownloadConfirmationPage extends StatelessWidget {
  const ResourceDownloadConfirmationPage({
    super.key,
    required this.onContinue,
    this.loading = false,
    this.error,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.currentFile = '',
    this.onCancel,
  });

  final Future<void> Function() onContinue;
  final bool loading;
  final String? error;
  final int receivedBytes;
  final int totalBytes;
  final String currentFile;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(28),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.cloud_download_rounded, size: 58),
                  const SizedBox(height: 24),
                  Text(
                    'DOWNLOAD GAME RESOURCES',
                    style: theme.textTheme.labelLarge?.copyWith(
                      letterSpacing: 1.8,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Ready to prepare GTN2?',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'GTN2 downloads its signed game package separately from the app, then verifies every file before activation. The installed package stays available offline. If online delivery is not configured yet or a download fails, GTN2 uses its verified bundled recovery package.',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.offline_bolt_rounded),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Signed game package · verified before launch',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ],
                  if (loading) ...[
                    const SizedBox(height: 20),
                    LinearProgressIndicator(
                      value: totalBytes > 0
                          ? (receivedBytes / totalBytes).clamp(0.0, 1.0)
                          : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      totalBytes > 0
                          ? '${(receivedBytes / totalBytes * 100).round()}% · ${(receivedBytes / 1024).toStringAsFixed(0)} KB / ${(totalBytes / 1024).toStringAsFixed(0)} KB'
                          : 'Connecting to the package server…',
                    ),
                    if (currentFile.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        currentFile,
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: onCancel,
                        child: const Text('Cancel download'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: loading ? null : onContinue,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        loading
                            ? 'PREPARING GAME PACKAGE…'
                            : 'DOWNLOAD AND CONTINUE',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
