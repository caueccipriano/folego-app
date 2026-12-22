import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folego/core/privacy/financial_privacy.dart';
import 'package:folego/data/models/budget_overview_item.dart';
import 'package:folego/data/models/financial_space.dart';
import 'package:folego/data/models/monthly_money_summary.dart';
import 'package:folego/data/models/upcoming_events.dart';
import 'package:folego/data/models/wallet_overview.dart';
import 'package:folego/data/repositories/folego_repository.dart';
import 'package:folego/features/home/manual_overview_screen.dart';
import 'package:folego/shared/widgets/responsive_navigation_shell.dart';
import 'package:intl/date_symbol_data_local.dart';

class _Repository implements FolegoRepository {
  final months = <DateTime>[];
  List<Object>? transfer;
  @override
  Future<String> registerTransfer({
    required String spaceId,
    required String fromAccountId,
    required String toAccountId,
    required num amount,
    required String description,
    required DateTime occurredAt,
    required String externalId,
  }) async {
    transfer = [
      spaceId,
      fromAccountId,
      toAccountId,
      amount,
      description,
      externalId,
    ];
    return 'transfer-id';
  }

  @override
  Future<MonthlyMoneySummary> getMonthlyMoneySummary({
    required String spaceId,
    DateTime? periodMonth,
  }) async {
    months.add(periodMonth!);
    return MonthlyMoneySummary.fromJson({
      'period_month': periodMonth.toIso8601String(),
      'income_amount': 6000,
      'competence_net': 1700,
      'cash_inflow': 6000,
      'cash_outflow': 2000,
    });
  }

  @override
  Future<WalletOverview> getWalletOverview({required String spaceId}) async =>
      WalletOverview.fromJson({
        'summary': {'total_cash': 1234},
        'accounts': [
          {
            'id': 'a',
            'name': 'Conta de teste',
            'type': 'checking',
            'balance': 1234,
          },
          {'id': 'b', 'name': 'Outra conta', 'type': 'checking', 'balance': 0},
        ],
      });

  @override
  Future<List<BudgetOverviewItem>> getBudgetOverview({
    required String spaceId,
    required DateTime periodMonth,
  }) async => [];

  @override
  Future<List<UpcomingEvent>> getUpcomingEvents(
    String spaceId, {
    DateTime? from,
    int days = 30,
  }) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async => initializeDateFormatting('pt_BR'));
  testWidgets('manual desktop menu exposes direct destinations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: ResponsiveNavigationShell(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          pages: List.generate(5, (i) => Text('page $i')),
          manualMenu: [
            ManualFinanceNavAction(
              'Visão geral',
              Icons.home_outlined,
              () {},
              selected: true,
            ),
            ManualFinanceNavAction(
              'Categorias',
              Icons.category_outlined,
              () => tapped = true,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Visão geral'), findsOneWidget);
    await tester.tap(find.text('Categorias'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
  testWidgets('manual transfer sends one validated movement', (tester) async {
    tester.view.physicalSize = const Size(800, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _Repository();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ManualOverviewScreen(
            space: const FinancialSpace(id: 'test', name: 'Finanças'),
            repository: repo,
            onOpenWallet: (_) {},
            onOpenLimits: () {},
            onOpenReports: () {},
            onOpenAgenda: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Nova transferência'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Conta de teste').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Outra conta').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '25,00');
    await tester.tap(find.text('Salvar transferência'));
    await tester.pumpAndSettle();
    expect(repo.transfer?.take(5).toList(), [
      'test',
      'a',
      'b',
      25.0,
      'Transferência entre contas',
    ]);
    expect(repo.transfer?.last, startsWith('folego-transfer-'));
    expect(tester.takeException(), isNull);
  });
  for (final width in [320.0, 1280.0]) {
    testWidgets('manual overview fits $width and switches months', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository();
      addTearDown(() => FinancialPrivacy.hidden.value = false);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ManualOverviewScreen(
              space: const FinancialSpace(id: 'test', name: 'Finanças'),
              repository: repo,
              onOpenWallet: (_) {},
              onOpenLimits: () {},
            onOpenReports: () {},
            onOpenAgenda: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Visão geral'), findsOneWidget);
      expect(find.byTooltip('Nova despesa'), findsOneWidget);
      expect(find.byTooltip('Nova receita'), findsOneWidget);
      expect(find.text('Despesa mensal'), findsOneWidget);
      expect(repo.months, hasLength(1));
      expect(tester.takeException(), isNull);
      final initial = repo.months.single;
      await tester.tap(find.byTooltip('Mês anterior'));
      await tester.pumpAndSettle();
      expect(repo.months.last, DateTime(initial.year, initial.month - 1));
      FinancialPrivacy.hidden.value = true;
      await tester.pumpAndSettle();
      expect(find.text(FinancialPrivacy.maskMoney()), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
