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
import 'package:intl/date_symbol_data_local.dart';

class _Repository implements FolegoRepository {
  final months = <DateTime>[];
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
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Visão geral'), findsOneWidget);
      expect(find.text('Nova despesa'), findsOneWidget);
      expect(find.text('Nova receita'), findsOneWidget);
      expect(find.text('Despesas por competência'), findsOneWidget);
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
