import 'package:material_ui/material_ui.dart';

import '../core/game/game_engine.dart';
import '../core/numbers/big_number.dart';
import '../core/progression/progression_state.dart';

/// The focused play surface for the incremental number-guessing redesign.
/// Gameplay and save transactions remain owned by the Dart host in main.dart.
class IncrementalGamePage extends StatelessWidget {
  const IncrementalGamePage({
    super.key,
    required this.game,
    required this.progression,
    required this.controller,
    required this.onGuess,
    required this.onNewGame,
    required this.onUpgradeShop,
    required this.onPrestige,
    required this.onSettings,
    required this.loading,
    required this.message,
    required this.playerName,
    required this.packageVersion,
    this.incomePerSecond,
  });

  final GameState game;
  final ProgressionState progression;
  final TextEditingController controller;
  final VoidCallback onGuess;
  final VoidCallback onNewGame;
  final VoidCallback onUpgradeShop;
  final VoidCallback onPrestige;
  final VoidCallback onSettings;
  final bool loading;
  final String message;
  final String playerName;
  final int packageVersion;
  final BigNumber? incomePerSecond;

  Color _feedbackColor(ColorScheme scheme) {
    return switch (game.lastResult) {
      GuessResult.tooLow => scheme.tertiary,
      GuessResult.tooHigh => scheme.secondary,
      GuessResult.correct => const Color(0xFF70D6A0),
      GuessResult.outOfRange || null => scheme.onSurfaceVariant,
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final feedback = switch (game.lastResult) {
      GuessResult.tooLow => 'TOO LOW',
      GuessResult.tooHigh => 'TOO HIGH',
      GuessResult.correct => 'CORRECT · NEXT ROUND READY',
      GuessResult.outOfRange => 'OUT OF RANGE',
      null => 'YOUR NEXT GUESS',
    };

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF0B1020) : const Color(0xFFF4F3FA),
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: dark
                ? const [
                    Color(0xFF171B38),
                    Color(0xFF0B1020),
                    Color(0xFF101D2C),
                  ]
                : const [
                    Color(0xFFE8E6FF),
                    Color(0xFFF8F7FC),
                    Color(0xFFE4F6F5),
                  ],
          ),
        ),
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 720;
              final content = _buildContent(context, scheme, feedback);
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 920),
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: wide ? 32 : 18,
                      vertical: 14,
                    ),
                    child: content,
                  ),
                ),
              );
            },
          ),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: 0,
        onDestinationSelected: (index) {
          switch (index) {
            case 1:
              onUpgradeShop();
              break;
            case 2:
              onPrestige();
              break;
            case 3:
              showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Your statistics'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _statLine('Total guesses', progression.totalGuesses),
                      _statLine('Correct guesses', progression.correctGuesses),
                      _statLine('Best streak', progression.bestStreak),
                      _statLine('Prestige resets', progression.prestigeResets),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              );
              break;
            case 4:
              onSettings();
              break;
          }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.bolt_rounded), label: 'Play'),
          NavigationDestination(
            icon: Icon(Icons.upgrade_rounded),
            label: 'Upgrades',
          ),
          NavigationDestination(
            icon: Icon(Icons.autorenew_rounded),
            label: 'Prestige',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_rounded),
            label: 'Stats',
          ),
          NavigationDestination(
            icon: Icon(Icons.tune_rounded),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    ColorScheme scheme,
    String feedback,
  ) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(Icons.tag_rounded, color: scheme.onPrimary, size: 25),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'GTN2  ·  PACKAGE V$packageVersion',
                    style: theme.textTheme.labelLarge?.copyWith(
                      letterSpacing: 1.6,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    'Hey, $playerName',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Settings',
              onPressed: onSettings,
              icon: const Icon(Icons.settings_rounded),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _moneyPanel(context),
        const SizedBox(height: 18),
        Expanded(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'FIND THE NUMBER',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: scheme.primary,
                      letterSpacing: 2.2,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${game.minimum} — ${game.maximum}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Guess the hidden number. Build your streak. Earn more.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 22),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: scheme.surface.withValues(alpha: 0.86),
                      borderRadius: BorderRadius.circular(28),
                      border: Border.all(
                        color: scheme.outlineVariant.withValues(alpha: 0.65),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: scheme.shadow.withValues(alpha: 0.10),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Text(
                          feedback,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: _feedbackColor(scheme),
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: controller,
                          enabled: !loading,
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineLarge?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                          decoration: InputDecoration(
                            hintText: 'Your guess',
                            filled: true,
                            fillColor: scheme.surfaceContainerHighest,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(20),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              vertical: 18,
                            ),
                          ),
                          onSubmitted: (_) => onGuess(),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: FilledButton.icon(
                            onPressed: loading ? null : onGuess,
                            icon: const Icon(Icons.casino_rounded),
                            label: const Text('MAKE A GUESS'),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          message,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        if (game.isComplete) ...[
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: onNewGame,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Start another round'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Row(
          children: [
            _miniStat(
              context,
              Icons.local_fire_department_rounded,
              '${progression.currentStreak}',
              'STREAK',
            ),
            const SizedBox(width: 10),
            _miniStat(
              context,
              Icons.check_circle_rounded,
              '${progression.correctGuesses}',
              'CORRECT',
            ),
            const SizedBox(width: 10),
            _miniStat(
              context,
              Icons.bolt_rounded,
              incomePerSecond?.toString() ?? '0',
              'MONEY / SEC',
            ),
          ],
        ),
      ],
    );
  }

  Widget _moneyPanel(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 17),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF775BFF), Color(0xFF4E86E8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33775BFF),
            blurRadius: 22,
            offset: Offset(0, 9),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(
            Icons.account_balance_wallet_rounded,
            color: Colors.white,
            size: 28,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'YOUR MONEY',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white70,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  progression.money.toString(),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          Icon(Icons.trending_up_rounded, color: scheme.onPrimary, size: 28),
        ],
      ),
    );
  }

  Widget _miniStat(
    BuildContext context,
    IconData icon,
    String value,
    String label,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
        decoration: BoxDecoration(
          color: scheme.surface.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: scheme.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        child: Column(
          children: [
            Icon(icon, size: 18, color: scheme.primary),
            const SizedBox(height: 5),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w900),
            ),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontSize: 9,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _statLine(String label, int value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text('$value', style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    ),
  );
}
