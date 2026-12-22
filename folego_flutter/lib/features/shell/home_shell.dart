import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/notifications/notification_adapter_factory.dart';
import '../../core/navigation/push_route.dart';
import '../../core/privacy/financial_privacy.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/folego_motion.dart';
import '../../core/notifications/notification_runtime.dart';
import '../../core/notifications/notification_service.dart';
import '../../core/realtime/realtime_invalidation.dart';
import '../../core/realtime/realtime_session.dart';
import '../../data/models/financial_space.dart';
import '../../data/repositories/folego_repository.dart';
import '../../data/repositories/folego_repository_notifications.dart';
import '../../shared/widgets/responsive_navigation_shell.dart';
import '../home/manual_overview_screen.dart';
import '../home/upcoming_events_screen.dart';
import '../home/financial_analytics_screen.dart';
import '../profile/category_management_screen.dart';
import '../profile/financial_organization_screen.dart';
import 'more_tools_sheet.dart';
import 'financial_ai_screen.dart';
import '../goals/goals_screen.dart';
import '../diary/diary_screen.dart';
import '../home/home_wallet_navigation_scope.dart';
import '../plan/flexible_budget_navigation_scope.dart';
import '../plan/flexible_budget_screen.dart';
import '../plan/plan_screen.dart';
import '../plan/projection_navigation_scope.dart';
import '../profile/profile_screen.dart';
import '../transactions/transactions_screen.dart';
import '../wallet/wallet_screen.dart';

int homeIndexForPushRoute(String? route) {
  if (route == null || route.isEmpty || route == '/' || route == '/agenda') {
    return 0;
  }
  if (route.startsWith('/transactions')) return 1;
  if (route.startsWith('/plan')) return 2;
  if (pushWalletDebtId(route) != null || pushWalletInvoiceTarget(route) != null)
    return 3;
  if (route.startsWith('/wallet')) return 3;
  if (route.startsWith('/profile')) return 4;
  return 0;
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.space,
    required this.repository,
    this.realtimeEventSource,
  });

  final FinancialSpace space;
  final FolegoRepository repository;
  final AppRealtimeEventSource? realtimeEventSource;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;
  int _projectionRequestToken = 0;
  int _walletRequestToken = 0;
  int _walletSelectedSection = 0;
  late final RealtimeInvalidationCoordinator _realtimeCoordinator;
  late final RealtimeSessionController _realtimeSession;
  late final NotificationService _notificationService;
  late final NotificationRuntimeController _notificationRuntime;
  late final RealtimeRefreshBinding _notificationRealtimeBinding;

  @override
  void initState() {
    super.initState();
    _index = homeIndexForPushRoute(Uri.base.queryParameters['push_route']);
    _realtimeCoordinator = RealtimeInvalidationCoordinator();
    _realtimeSession = RealtimeSessionController(
      coordinator: _realtimeCoordinator,
      eventSource:
          widget.realtimeEventSource ??
          SupabaseRealtimeEventSource(Supabase.instance.client),
    );
    _notificationService = NotificationService(
      adapter: createNotificationSchedulerAdapter(Supabase.instance.client),
      loadPreferences: widget.repository.getNotificationPreferences,
      loadUpcoming: (spaceId, preferences, horizonDays) =>
          widget.repository.getNotificationUpcomingEvents(
            spaceId,
            preferences: preferences,
            horizonDays: horizonDays,
          ),
    );
    _notificationRuntime = NotificationRuntimeController(_notificationService);
    _notificationRealtimeBinding = _realtimeCoordinator.bind(
      domain: AppRealtimeDomain.notifications,
      onRefresh: _syncActiveNotifications,
    );
    AppRealtimeRegistry.attach(_realtimeCoordinator);
    NotificationServiceRegistry.attach(_notificationService);
    WidgetsBinding.instance.addObserver(this);
    unawaited(_activateSpace(widget.space.id));
  }

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.space.id != widget.space.id) {
      unawaited(_switchSpace(widget.space.id));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_syncActiveNotifications());
    }
  }

  Future<void> _activateSpace(String spaceId) async {
    await _realtimeSession.switchSpace(spaceId);
    try {
      await _notificationRuntime.activateSpace(spaceId);
    } catch (_) {
      // Notification scheduling is additive. Agenda and the rest of the app
      // remain usable if the adapter/backend is temporarily unavailable.
    }
  }

  Future<void> _switchSpace(String spaceId) async {
    await _activateSpace(spaceId);
    if (!mounted) return;
    _realtimeCoordinator.invalidateAll();
  }

  Future<void> _syncActiveNotifications() async {
    try {
      await _notificationRuntime.onAppResumed();
    } catch (_) {
      // Best-effort sync; never block app resume or financial navigation.
    }
  }

  void _openProjection() {
    setState(() {
      _index = 2;
      _projectionRequestToken += 1;
    });
  }

  void _openWalletSection(int section) {
    // Keep all account and invoice data in the existing Wallet backend.
    setState(() {
      _walletSelectedSection = section == 1 ? 1 : 0;
      _walletRequestToken += 1;
      _index = 3;
    });
  }

  Future<void> _openFlexibleBudget() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => FlexibleBudgetScreen(
          repository: widget.repository,
          spaceId: widget.space.id,
        ),
      ),
    );
    if (!mounted || changed != true) return;
    _realtimeCoordinator.invalidateDomains({
      AppRealtimeDomain.home,
      AppRealtimeDomain.plan,
    });
  }

  Future<void> _openManualDestination(Widget screen) async {
    await Navigator.of(
      context,
    ).push<void>(MaterialPageRoute<void>(builder: (_) => screen));
    if (mounted) _realtimeCoordinator.invalidateAll();
  }

  List<ManualFinanceNavAction> _manualMenu() => [
    ManualFinanceNavAction(
      'Visão geral',
      Icons.dashboard_outlined,
      () => setState(() => _index = 0),
      selected: _index == 0,
    ),
    ManualFinanceNavAction(
      'Lançamentos',
      Icons.receipt_long_outlined,
      () => setState(() => _index = 1),
      selected: _index == 1,
    ),
    ManualFinanceNavAction(
      'Agenda',
      Icons.calendar_month_outlined,
      () => unawaited(
        _openManualDestination(
          UpcomingEventsScreen(
            repository: widget.repository,
            spaceId: widget.space.id,
          ),
        ),
      ),
    ),
    ManualFinanceNavAction(
      'Relatórios',
      Icons.bar_chart_outlined,
      () => unawaited(
        _openManualDestination(
          FinancialAnalyticsScreen(
            repository: widget.repository,
            spaceId: widget.space.id,
          ),
        ),
      ),
    ),
    ManualFinanceNavAction(
      'Limite de gastos',
      Icons.track_changes_outlined,
      () => unawaited(_openFlexibleBudget()),
    ),
    ManualFinanceNavAction(
      'Planejamento',
      Icons.insights_outlined,
      () => setState(() => _index = 2),
      selected: _index == 2,
    ),
    ManualFinanceNavAction(
      'Contas',
      Icons.account_balance_outlined,
      () => _openWalletSection(0),
      sectionStart: true,
      selected: _index == 3 && _walletSelectedSection == 0,
    ),
    ManualFinanceNavAction(
      'Cartões',
      Icons.credit_card_outlined,
      () => _openWalletSection(1),
      selected: _index == 3 && _walletSelectedSection == 1,
    ),
    ManualFinanceNavAction(
      'Categorias',
      Icons.category_outlined,
      () => unawaited(
        _openManualDestination(
          CategoryManagementScreen(
            repository: widget.repository,
            spaceId: widget.space.id,
          ),
        ),
      ),
    ),
    ManualFinanceNavAction(
      'Tags',
      Icons.label_outline,
      () => unawaited(
        _openManualDestination(
          FinancialOrganizationScreen(
            repository: widget.repository,
            spaceId: widget.space.id,
          ),
        ),
      ),
    ),
    ManualFinanceNavAction(
      'Mais ferramentas',
      Icons.apps_outlined,
      () => unawaited(_openTools()),
    ),
    ManualFinanceNavAction(
      'Configurações',
      Icons.settings_outlined,
      () => setState(() => _index = 4),
      selected: _index == 4,
    ),
  ];

  /// Secondary destinations remain available without competing with the
  /// everyday Hoje / Movimentos / Futuro navigation.
  Future<void> _openTools() async {
    final target = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: false,
      sheetAnimationStyle: FolegoMotion.sheetStyle(context),
      backgroundColor: AppColors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: MoreToolsSheet(
          onSelected: (destination) => Navigator.pop(sheetContext, destination),
        ),
      ),
    );
    if (!mounted || target == null) return;
    switch (target) {
      case 0:
        setState(() => _index = 3);
        return;
      case 1:
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: GoalsScreen(
                repository: widget.repository,
                spaceId: widget.space.id,
              ),
            ),
          ),
        );
        return;
      case 2:
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => DiaryScreen(
              repository: widget.repository,
              spaceId: widget.space.id,
            ),
          ),
        );
        return;
      case 3:
        setState(() => _index = 4);
        return;
      case 4:
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => FinancialAiScreen(
              client: Supabase.instance.client,
              spaceId: widget.space.id,
              onOpenPlan: () {
                Navigator.of(context).pop();
                if (mounted) setState(() => _index = 2);
              },
            ),
          ),
        );
        return;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationRealtimeBinding.dispose();
    NotificationServiceRegistry.detach(_notificationService);
    _notificationRuntime.dispose();
    AppRealtimeRegistry.detach(_realtimeCoordinator);
    unawaited(_realtimeSession.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: FinancialPrivacy.hidden,
      builder: (context, hidden, child) {
        final pushRoute = Uri.base.queryParameters['push_route'];
        final pages = [
          ManualOverviewScreen(
            space: widget.space,
            repository: widget.repository,
            onOpenWallet: _openWalletSection,
            onOpenLimits: () => unawaited(_openFlexibleBudget()),
          ),
          TransactionsScreen(
            repository: widget.repository,
            space: widget.space,
            initialPushRoute: pushRoute,
          ),
          PlanScreen(
            repository: widget.repository,
            spaceId: widget.space.id,
            projectionOpenToken: _projectionRequestToken,
          ),
          WalletScreen(
            repository: widget.repository,
            spaceId: widget.space.id,
            initialPushRoute: pushRoute,
            requestedSection: _walletSelectedSection,
            sectionOpenToken: _walletRequestToken,
          ),
          ProfileScreen(
            client: Supabase.instance.client,
            repository: widget.repository,
            spaceId: widget.space.id,
          ),
        ];

        return HomeWalletNavigationScope(
          onOpenSection: _openWalletSection,
          child: ProjectionNavigationScope(
            onOpen: _openProjection,
            child: FlexibleBudgetNavigationScope(
              onOpen: () => unawaited(_openFlexibleBudget()),
              child: ResponsiveNavigationShell(
                // Heavy financial sections fetch data only when first opened.
                // Visited sections remain mounted to preserve their state.
                lazyMount: true,
                manualMenu: _manualMenu(),
                selectedIndex: _index,
                onDestinationSelected: (value) {
                  if (_index == value) return;
                  setState(() => _index = value);
                },
                pages: pages,
                onOpenTools: () => unawaited(_openTools()),
              ),
            ),
          ),
        );
      },
    );
  }
}
