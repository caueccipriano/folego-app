import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:folego/data/models/budget_overview_item.dart';
import 'package:folego/data/models/monthly_money_summary.dart';
import 'package:folego/data/repositories/folego_repository.dart';
import 'package:folego/features/home/manual_reports_screen.dart';
import 'package:folego/features/plan/manual_limits_screen.dart';

class _Repository implements FolegoRepository {
  final months = <DateTime>[];
  @override
  Future<List<BudgetOverviewItem>> getBudgetOverview({
    required String spaceId,
    required DateTime periodMonth,
  }) async {
    months.add(periodMonth);
    return [
      const BudgetOverviewItem(
        categoryId: 'fake',
        categoryName: 'Alimentação',
        essential: false,
        plannedAmount: 100,
        actualAmount: 25,
        remainingAmount: 75,
        warningThreshold: .7,
        criticalThreshold: .9,
        usageRatio: .25,
        status: 'ok',
      ),
    ];
  }

  @override
  Future<MonthlyMoneySummary> getMonthlyMoneySummary({
    required String spaceId,
    DateTime? periodMonth,
  }) async => MonthlyMoneySummary.fromJson({
    'period_month': periodMonth!.toIso8601String(),
    'income_amount': 3000,
    'competence_net': 25,
  });
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  setUpAll(() => initializeDateFormatting('pt_BR'));
  for (final width in [320.0, 1280.0]) {
    testWidgets('monthly limits and reports fit width $width', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ManualLimitsScreen(repository: repo, spaceId: 'test'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Alimentação'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Mês anterior'));
      await tester.pumpAndSettle();
      expect(repo.months.length, 2);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ManualReportsScreen(repository: repo, spaceId: 'test'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Categorias'), findsOneWidget);
      expect(find.text('Alimentação'), findsOneWidget);
      await tester.ensureVisible(find.text('Entradas x Saídas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Entradas x Saídas'));
      await tester.pumpAndSettle();
      expect(find.text('Entradas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
