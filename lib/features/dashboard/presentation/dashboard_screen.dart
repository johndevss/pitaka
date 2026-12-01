// lib/screens/dashboard.dart

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:pitaka/features/account/controllers/account_providers.dart';
import 'package:pitaka/features/account/controllers/account_group_providers.dart';
import 'package:pitaka/features/account/models/account.dart';
import 'package:pitaka/features/transaction/controllers/transaction_providers.dart';
import 'package:pitaka/core/providers/update_provider.dart';
import 'package:pitaka/features/transaction/models/transaction_model.dart';
import 'package:pitaka/core/utils/currency_formatter.dart';
import 'package:pitaka/features/account/presentation/widgets/account_card.dart';
import 'package:pitaka/features/dashboard/presentation/widgets/update_dialog.dart';
import 'package:pitaka/core/widgets/transaction_tile.dart';
import 'package:pitaka/features/transaction/presentation/expense_screen.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountsAsync = ref.watch(accountsProvider);
    final groupsAsync = ref.watch(accountGroupsProvider);
    final equityAsync = ref.watch(totalEquityByCurrencyProvider);
    final transactionsAsync = ref.watch(allTransactionsProvider);

    // Listen for automatic update checks
    ref.listen<AsyncValue<Map<String, dynamic>?>>(updateCheckProvider, (
      previous,
      next,
    ) {
      final updateInfo = next.value;
      if (previous?.value == null && updateInfo != null && context.mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => UpdateDialog(updateInfo: updateInfo),
        );
      }
      if (next.hasError && previous?.hasError != true && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not check for updates. Check your connection.',
            ),
          ),
        );
      }
    });

    return Scaffold(
      backgroundColor: const Color(0xFFF5F7F5), // Background token
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          ),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Good day',
                          style: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade600,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        // The new manual update button
                        IconButton(
                          icon: const Icon(Icons.system_update, size: 20),
                          color: Colors.grey.shade600,
                          onPressed: () async {
                            final updateService = ref.read(
                              updateServiceProvider,
                            );

                            Map<String, dynamic>? updateInfo;
                            Object? checkError;
                            try {
                              updateInfo = await updateService.checkForUpdate();
                            } catch (error) {
                              checkError = error;
                            }

                            if (!context.mounted) return;

                            if (updateInfo != null) {
                              showDialog(
                                context: context,
                                barrierDismissible: false,
                                builder: (_) =>
                                    UpdateDialog(updateInfo: updateInfo!),
                              );
                            } else {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    checkError == null
                                        ? 'Your app is up to date!'
                                        : 'Could not check for updates. Check your connection.',
                                  ),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    const Text(
                      'Your Wallet',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF222222),
                      ),
                    ),
                    const SizedBox(height: 20),
                    _EquityBadge(equityAsync: equityAsync),
                  ],
                ),
              ),
            ),

            // Accounts strip
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
                child: Text(
                  'Accounts',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey.shade800,
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: accountsAsync.when(
                data: (accounts) {
                  if (accounts.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          'No accounts yet — add one to see it here.',
                          style: TextStyle(color: Colors.grey.shade600),
                        ),
                      ),
                    );
                  }
                  return groupsAsync.when(
                    data: (groups) {
                      if (groups.isEmpty) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20),
                          child: Text('No account groups available.'),
                        );
                      }
                      final groupedAccounts = {
                        for (final group in groups) group.id!: <Account>[],
                      };
                      final fallbackGroup = groups.firstWhere(
                        (group) => group.name.toLowerCase() == 'other',
                        orElse: () => groups.first,
                      );
                      for (final account in accounts) {
                        final target =
                            groupedAccounts[account.groupId] ??
                            groupedAccounts[fallbackGroup.id]!;
                        target.add(account);
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final group in groups)
                            if (groupedAccounts[group.id]!.isNotEmpty) ...[
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  0,
                                  20,
                                  8,
                                ),
                                child: Text(
                                  group.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.grey.shade700,
                                  ),
                                ),
                              ),
                              SizedBox(
                                height: 190,
                                child: Builder(
                                  builder: (context) {
                                    final sortedAccounts =
                                        [...groupedAccounts[group.id]!]..sort(
                                          (a, b) =>
                                              b.balance.compareTo(a.balance),
                                        );
                                    return ListView.separated(
                                      physics: const BouncingScrollPhysics(),
                                      scrollDirection: Axis.horizontal,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 20,
                                      ),
                                      itemCount: sortedAccounts.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(width: 12),
                                      itemBuilder: (context, index) => SizedBox(
                                        width: 160,
                                        child: AccountCard(
                                          account: sortedAccounts[index],
                                          heroTagPrefix: 'dashboard',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 12),
                            ],
                        ],
                      );
                    },
                    loading: () => const SizedBox(
                      height: 190,
                      child: Center(child: CircularProgressIndicator()),
                    ),
                    error: (error, _) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text('Error loading groups: $error'),
                    ),
                  );
                },
                loading: () => const SizedBox(
                  height: 190,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (err, stack) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text('Error loading accounts: $err'),
                ),
              ),
            ),

            // Divider between accounts and transactions
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 28, 20, 4),
                child: Row(
                  children: [
                    Text(
                      'Recent Activity',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Colors.grey.shade800,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Divider(color: Colors.grey.shade300, thickness: 1),
                    ),
                  ],
                ),
              ),
            ),

            // Scrollable transaction stack
            transactionsAsync.when(
              data: (transactions) {
                if (transactions.isEmpty) {
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          'No transactions yet.',
                          style: TextStyle(color: Colors.grey.shade500),
                        ),
                      ),
                    ),
                  );
                }

                final grouped = _groupByDate(transactions);
                final dateKeys = grouped.keys.toList();

                return SliverList(
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final dateKey = dateKeys[index];
                    final dayTransactions = grouped[dateKey]!;

                    return Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dateKey,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.grey.shade500,
                              letterSpacing: 0.4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...dayTransactions.map(
                            (t) => TransactionTile(
                              transaction: t,
                              onTap: t.type == 'transfer'
                                  ? null
                                  : () {
                                      Navigator.of(context).push(
                                        MaterialPageRoute<void>(
                                          builder: (_) =>
                                              ExpenseScreen(transaction: t),
                                        ),
                                      );
                                    },
                            ),
                          ),
                        ],
                      ),
                    );
                  }, childCount: dateKeys.length),
                );
              },
              loading: () => const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
              error: (err, stack) => SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Text('Error loading transactions: $err'),
                ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        ),
      ),
    );
  }

  Map<String, List<TransactionModel>> _groupByDate(
    List<TransactionModel> transactions,
  ) {
    final sorted = [...transactions]
      ..sort((a, b) => b.transactionDate.compareTo(a.transactionDate));
    final Map<String, List<TransactionModel>> grouped = {};

    for (final t in sorted) {
      final label = _dateLabel(t.transactionDate);
      grouped.putIfAbsent(label, () => []).add(t);
    }
    return grouped;
  }

  String _dateLabel(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;

    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return DateFormat('MMMM d, y').format(date);
  }
}

/// Floating equity badge — square shape with rounded corners.
/// Shows totals grouped per currency (never blended).
class _EquityBadge extends StatelessWidget {
  final AsyncValue<Map<String, double>> equityAsync;

  const _EquityBadge({required this.equityAsync});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1F8A5B), // Primary Malachite Green
        borderRadius: BorderRadius.circular(20), // squared, rounded corners
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1F8A5B).withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'TOTAL EQUITY',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.white70,
              letterSpacing: 1.0,
            ),
          ),
          const SizedBox(height: 10),
          equityAsync.when(
            data: (totals) {
              if (totals.isEmpty) {
                return const Text(
                  '—',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                );
              }
              // Primary currency (PHP if present) shown large;
              final sortedEntries = totals.entries.toList()
                ..sort((a, b) => a.key == 'PHP' ? -1 : 1);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    formatMoney(
                      sortedEntries.first.value,
                      sortedEntries.first.key,
                    ),
                    style: const TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  if (sortedEntries.length > 1) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      children: sortedEntries.skip(1).map((entry) {
                        return Text(
                          formatMoney(entry.value, entry.key),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: Colors.white70,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              );
            },
            loading: () => const SizedBox(
              height: 32,
              width: 32,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            ),
            error: (err, stack) =>
                const Text('—', style: TextStyle(color: Colors.white70)),
          ),
        ],
      ),
    );
  }
}
