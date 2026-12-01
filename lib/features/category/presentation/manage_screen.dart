// lib/screens/manage/manage_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pitaka/core/services/encrypted_backup_service.dart';
import 'package:pitaka/features/category/controllers/category_providers.dart';
import 'package:pitaka/features/category/models/category.dart';
import 'package:pitaka/features/category/presentation/categories_screen.dart';
import 'package:pitaka/features/account/controllers/account_providers.dart';
import 'package:pitaka/features/account/controllers/account_group_providers.dart';
import 'package:pitaka/features/account/presentation/account_groups_screen.dart';
import 'package:pitaka/features/dashboard/controllers/daily_limit_providers.dart';
import 'package:pitaka/features/transaction/controllers/transaction_providers.dart';
import 'package:pitaka/core/utils/page_transitions.dart';

class ManageScreen extends ConsumerWidget {
  const ManageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoriesProvider);
    final categoryCount = categoriesAsync.maybeWhen(
      data: (categories) => categories.length,
      orElse: () => null,
    );

    return Scaffold(
      body: SafeArea(
        child: ListView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            // Header
            const Text(
              'Manage',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            Text(
              'Manage your accounts, categories, and more.',
              style: TextStyle(
                fontSize: 14,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),

            // Full-width rows
            _ManageListItem(
              icon: Icons.category_outlined,
              title: 'Categories',
              subtitle: categoryCount != null
                  ? '$categoryCount ${categoryCount == 1 ? 'category' : 'categories'}'
                  : 'Loading…',
              onTap: () {
                Navigator.of(
                  context,
                ).push(SmoothSlideRoute(page: const CategoriesScreen()));
              },
            ),
            const SizedBox(height: 10),
            _ManageListItem(
              icon: Icons.folder_open_outlined,
              title: 'Account Groups',
              subtitle: 'Create and organize account groups',
              onTap: () {
                Navigator.of(
                  context,
                ).push(SmoothSlideRoute(page: const AccountGroupsScreen()));
              },
            ),
            const SizedBox(height: 10),
            _ManageListItem(
              icon: Icons.flag_outlined,
              title: 'Personal Goals',
              subtitle: 'Coming Soon!',
              onTap: () {
                // TODO: Build personal goals screen
              },
            ),
            const SizedBox(height: 10),
            _ManageListItem(
              icon: Icons.subscriptions_outlined,
              title: 'Subscriptions',
              subtitle: 'Coming Soon!',
              onTap: () {
                // TODO: Build subscriptions screen
              },
            ),
            const SizedBox(height: 10),
            _ManageListItem(
              icon: Icons.speed,
              title: 'Daily Limit',
              subtitle: 'Coming Soon!',
              onTap: () {
                // TODO: Build daily limit screen
              },
            ),
            const SizedBox(height: 10),
            _ManageListItem(
              icon: Icons.percent_outlined,
              title: 'Interest settings',
              subtitle: 'Coming Soon!',
              onTap: () {
                // TODO: Build interest settings screen
              },
            ),
            const SizedBox(height: 20),

            // Two-per-row section (like Travel/Tags/Tools/Overview)
            Row(
              children: [
                Expanded(
                  child: _ManageListItem(
                    icon: Icons.download_outlined,
                    title: 'Backup',
                    subtitle: 'Encrypted export',
                    onTap: () {
                      _exportBackup(context);
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _ManageListItem(
                    icon: Icons.restore_outlined,
                    title: 'Restore',
                    subtitle: 'Import backup',
                    onTap: () {
                      _restoreBackup(context, ref);
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _exportBackup(BuildContext context) async {
  final passphrase = await _requestBackupPassphrase(context, confirm: true);
  if (passphrase == null || !context.mounted) return;

  try {
    await EncryptedBackupService().shareEncryptedBackup(passphrase);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Encrypted backup is ready to save.')),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Backup export failed: $error')));
  }
}

Future<void> _restoreBackup(BuildContext context, WidgetRef ref) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Replace local data?'),
      content: const Text(
        'Restoring replaces the accounts, categories, and transactions on this device. '
        'Export a backup of the current data first if you may need it.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final passphrase = await _requestBackupPassphrase(context);
  if (passphrase == null || !context.mounted) return;

  try {
    final restored = await EncryptedBackupService().restoreFromPicker(
      passphrase,
    );
    if (!context.mounted || !restored) return;

    ref.invalidate(accountsProvider);
    ref.invalidate(accountGroupsProvider);
    ref.invalidate(defaultAccountGroupIdProvider);
    ref.invalidate(accountBalanceProvider);
    ref.invalidate(totalEquityByCurrencyProvider);
    ref.invalidate(categoriesProvider);
    ref.invalidate(categoriesByTypeProvider(CategoryType.expense));
    ref.invalidate(categoriesByTypeProvider(CategoryType.income));
    ref.invalidate(allTransactionsProvider);
    ref.invalidate(todayTransactionsProvider);
    ref.invalidate(currentDailyLimitProvider);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Backup restored. Your local data has been replaced.'),
      ),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Backup restore failed: $error')));
  }
}

Future<String?> _requestBackupPassphrase(
  BuildContext context, {
  bool confirm = false,
}) async {
  final passphraseController = TextEditingController();
  final confirmationController = TextEditingController();
  try {
    return await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) {
          final passphrase = passphraseController.text;
          final confirmation = confirmationController.text;
          final passphraseIsValid = passphrase.trim().length >= 12;
          final confirmationMatches = !confirm || passphrase == confirmation;

          return AlertDialog(
            title: Text(
              confirm ? 'Create backup passphrase' : 'Backup passphrase',
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: passphraseController,
                  obscureText: true,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Passphrase',
                    helperText: 'Use at least 12 characters. Keep it safe.',
                  ),
                ),
                if (confirm) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmationController,
                    obscureText: true,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Confirm passphrase',
                      errorText: confirmation.isNotEmpty && !confirmationMatches
                          ? 'Passphrases do not match.'
                          : null,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: passphraseIsValid && confirmationMatches
                    ? () => Navigator.pop(dialogContext, passphrase)
                    : null,
                child: Text(confirm ? 'Create backup' : 'Continue'),
              ),
            ],
          );
        },
      ),
    );
  } finally {
    passphraseController.dispose();
    confirmationController.dispose();
  }
}

// Reusable row widget — with tactile haptics and spring press-down animations
class _ManageListItem extends StatefulWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const _ManageListItem({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  @override
  State<_ManageListItem> createState() => _ManageListItemState();
}

class _ManageListItemState extends State<_ManageListItem> {
  bool _isPressed = false;

  void _handleTapDown(_) {
    setState(() => _isPressed = true);
  }

  void _handleTapUp(_) {
    setState(() => _isPressed = false);
  }

  void _handleTapCancel() {
    setState(() => _isPressed = false);
  }

  void _handleTap() {
    HapticFeedback.lightImpact();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return GestureDetector(
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onTap: _handleTap,
      child: AnimatedScale(
        scale: _isPressed ? 0.98 : 1.0,
        duration: const Duration(milliseconds: 100),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: _isPressed
                ? theme.colorScheme.surfaceContainerHigh
                : theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 22, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (widget.subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle!,
                        style: TextStyle(
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
