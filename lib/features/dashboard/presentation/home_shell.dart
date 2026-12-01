import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pitaka/core/services/apk_update_service.dart';
import 'package:pitaka/features/account/controllers/account_providers.dart';
import 'package:pitaka/features/account/controllers/account_group_providers.dart';
import 'package:pitaka/features/account/models/institution.dart';
import 'package:pitaka/features/category/controllers/category_providers.dart';
import 'package:pitaka/features/category/models/category.dart';
import 'package:pitaka/core/utils/haptic_engine.dart';
import 'package:pitaka/core/utils/page_transitions.dart';
import 'package:pitaka/core/widgets/floating_nav_bar.dart';
import 'package:pitaka/features/account/presentation/accounts_screen.dart';
import 'package:pitaka/features/dashboard/presentation/dashboard_screen.dart';
import 'package:pitaka/features/transaction/presentation/expense_screen.dart';
import 'package:pitaka/features/transaction/presentation/transfer_screen.dart';
import 'package:pitaka/features/category/presentation/manage_screen.dart';
import 'package:pitaka/features/transaction/presentation/history_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  NavTab _selectedTab = NavTab.home;
  bool _isMenuOpen = false; // Tracks if the floating menu is currently open
  final ValueNotifier<bool> _isNavBarVisible = ValueNotifier<bool>(true);
  double _scrollAccumulator = 0;
  bool _isPrewarmed = false;
  late final PageController _pageController = PageController(
    initialPage: _selectedTab.index,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkPendingUpdate());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPendingUpdate();
  }

  Future<void> _checkPendingUpdate() async {
    final expectedVersion = await ApkUpdateService.takePendingVersion();
    if (expectedVersion == null || !mounted) return;

    final installedVersion = (await PackageInfo.fromPlatform()).version;
    if (!mounted) return;
    final installed = installedVersion
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
    final expected = expectedVersion
        .split('.')
        .map((part) => int.tryParse(part) ?? 0)
        .toList();
    var comparison = 0;
    for (var index = 0; index < 3; index++) {
      final installedPart = index < installed.length ? installed[index] : 0;
      final expectedPart = index < expected.length ? expected[index] : 0;
      if (installedPart != expectedPart) {
        comparison = installedPart.compareTo(expectedPart);
        break;
      }
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          comparison >= 0
              ? 'Pitaka updated to v$installedVersion.'
              : 'The update was not installed. You can try again from Home.',
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    _isNavBarVisible.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_isPrewarmed) {
      _isPrewarmed = true;
      _prewarmAssetsAndState();
    }
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    // Ignore horizontal scrolls (e.g. the accounts card carousel)
    if (notification.metrics.axis != Axis.vertical) {
      return false;
    }

    final metrics = notification.metrics;

    // Always keep visible when near the top of the screen (e.g. top 20px)
    if (metrics.pixels <= 20) {
      if (!_isNavBarVisible.value) {
        _isNavBarVisible.value = true;
      }
      _scrollAccumulator = 0;
      return true;
    }

    if (notification is ScrollUpdateNotification) {
      final delta = notification.scrollDelta ?? 0;

      if (delta > 0) {
        // Scrolling down (finger dragging up / content moving up)
        if (_scrollAccumulator < 0) _scrollAccumulator = 0;
        _scrollAccumulator += delta;

        if (_scrollAccumulator >= 12 && _isNavBarVisible.value) {
          _isNavBarVisible.value = false;
          _scrollAccumulator = 0;
        }
      } else if (delta < 0) {
        // Scrolling up (finger dragging down / content moving down)
        if (_scrollAccumulator > 0) _scrollAccumulator = 0;
        _scrollAccumulator += delta; // delta is negative

        if (_scrollAccumulator <= -8 && !_isNavBarVisible.value) {
          _isNavBarVisible.value = true;
          _scrollAccumulator = 0;
        }
      }
    }

    return true;
  }

  void _prewarmAssetsAndState() {
    // 1. Precache institution icons into GPU memory to eliminate image decoding jank on first screen open
    for (final inst in InstitutionRegistry.all) {
      precacheImage(
        AssetImage('assets/icons/institutions/${inst.iconKey}.png'),
        context,
        onError: (exception, stackTrace) {},
      );
    }

    // 2. Pre-read category and account state into Riverpod cache so frame 0 doesn't wait for SQLite queries
    ref.read(categoriesByTypeProvider(CategoryType.expense));
    ref.read(categoriesByTypeProvider(CategoryType.income));
    ref.read(accountsProvider);
    ref.read(accountGroupsProvider);
  }

  static const List<Widget> _screens = [
    DashboardScreen(),
    AccountsScreen(),
    ManageScreen(),
    HistoryScreen(),
  ];

  void _onTabSelected(NavTab tab) {
    if (_selectedTab != tab) {
      HapticEngine.selection();
      setState(() => _selectedTab = tab);
      _pageController.animateToPage(
        tab.index,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onPageChanged(int index) {
    final newTab = NavTab.values[index];
    if (_selectedTab != newTab) {
      HapticEngine.selection();
      setState(() => _selectedTab = newTab);
    }
  }

  void _onAddLongPressed() {
    Navigator.of(context).push(
      SmoothExpandRoute(
        alignment: const Alignment(0.0, 0.75),
        page: const ExpenseScreen(initialIsExpense: true),
      ),
    );
  }

  void _onAddPressed() {
    HapticEngine.medium();
    // Turn button state to 'X' and gray
    setState(() => _isMenuOpen = true);

    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: Colors.transparent, // No background overlay shadow
      transitionDuration: const Duration(
        milliseconds: 150,
      ), // Faster animation speed (150ms)
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 92),
            child: Material(
              color: Colors.transparent,
              child: Container(
                width: 210,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: Colors.grey.shade200),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _MenuOption(
                      icon: Icons.arrow_upward_rounded,
                      color: const Color(0xFF2E9F5D),
                      label: 'Income',
                      onTap: () {
                        final nav = Navigator.of(context);
                        Navigator.of(dialogContext).pop();
                        nav.push(
                          SmoothExpandRoute(
                            alignment: const Alignment(0.0, 0.68),
                            page: const ExpenseScreen(initialIsExpense: false),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1, color: Color(0xFFF5F7F5)),
                    _MenuOption(
                      icon: Icons.arrow_downward_rounded,
                      color: const Color(0xFFD64545),
                      label: 'Expense',
                      onTap: () {
                        final nav = Navigator.of(context);
                        Navigator.of(dialogContext).pop();
                        nav.push(
                          SmoothExpandRoute(
                            alignment: const Alignment(0.0, 0.75),
                            page: const ExpenseScreen(initialIsExpense: true),
                          ),
                        );
                      },
                    ),
                    const Divider(height: 1, color: Color(0xFFF5F7F5)),
                    _MenuOption(
                      icon: Icons.swap_horiz_rounded,
                      color: const Color(0xFF2D88D4),
                      label: 'Transfer',
                      onTap: () {
                        final nav = Navigator.of(context);
                        Navigator.of(dialogContext).pop();
                        nav.push(
                          SmoothExpandRoute(
                            alignment: const Alignment(0.0, 0.82),
                            page: const TransferScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (context, anim, secondaryAnim, child) {
        return ScaleTransition(
          scale: CurvedAnimation(
            parent: anim,
            curve: Curves.easeOutCubic, // Fast and snappy exit/entry
          ),
          alignment: Alignment.bottomCenter,
          child: FadeTransition(opacity: anim, child: child),
        );
      },
    ).then((_) {
      // Revert button back to '+' when menu closes
      if (mounted) {
        setState(() => _isMenuOpen = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    // Run background interest posting check on app launch
    ref.watch(autoInterestPostingProvider);

    return Scaffold(
      extendBody: true,
      body: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: PageView(
          controller: _pageController,
          physics: const ClampingScrollPhysics(),
          onPageChanged: _onPageChanged,
          children: _screens,
        ),
      ),
      bottomNavigationBar: ValueListenableBuilder<bool>(
        valueListenable: _isNavBarVisible,
        builder: (context, isVisible, child) {
          return AnimatedSlide(
            duration: Duration(milliseconds: isVisible ? 280 : 200),
            curve: isVisible ? Curves.easeOutCubic : Curves.easeInCubic,
            offset: isVisible ? Offset.zero : const Offset(0, 2),
            child: child!,
          );
        },
        child: FloatingNavBar(
          selectedTab: _selectedTab,
          isMenuOpen: _isMenuOpen,
          onTabSelected: _onTabSelected,
          onAddPressed: _onAddPressed,
          onAddLongPressed: _onAddLongPressed,
        ),
      ),
    );
  }
}

class _MenuOption extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const _MenuOption({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 14),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF222222),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
