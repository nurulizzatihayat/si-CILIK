import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicilik/nutrition.dart';
import 'package:sicilik/recipe.dart';

class _TestNutritionRepository extends NutritionRepository {
  @override
  Future<Map<String, Map<String, dynamic>>> children(String owner) async => {
    'child': {
      'birth': DateTime.now()
          .subtract(const Duration(days: 365 * 5))
          .toIso8601String()
          .split('T')
          .first,
    },
  };

  @override
  Future<Map<String, Recipe>> recipes() async => {};

  @override
  Future<Map<String, dynamic>> intake(
    String owner,
    String child,
    String day,
  ) async => {};
}

void main() {
  testWidgets('Reference meals and nutrient totals follow the selected age', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MealPlanPage(
            ownerId: 'owner',
            repository: _TestNutritionRepository(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Pengambilan Nutrien'), findsNothing);

    final breakfast = find.descendant(
      of: find.byTooltip('Sarapan selesai'),
      matching: find.byType(Checkbox),
    );
    for (final (age, energy) in [
      ('6–8 bulan', '7.55 kcal'),
      ('9–11 bulan', '7.55 kcal'),
      ('1–3 tahun', '170.16 kcal'),
      ('4–6 tahun', '300.15 kcal'),
    ]) {
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text(age).last);
      await tester.pumpAndSettle();
      expect(find.text(energy), findsNothing);
      await tester.tap(breakfast);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Pengambilan Nutrien'), 200);
      expect(find.text(energy), findsOneWidget);
    }
    expect(find.text('13.86 g'), findsOneWidget);
    expect(find.text('316.59 mg'), findsOneWidget);
    expect(find.text('1.51 mg'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
