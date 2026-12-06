import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timer_reminder/data/common_medicines.dart';
import 'package:timer_reminder/widgets/medicine_autocomplete_field.dart';

void main() {
  group('suggestMedicines', () {
    test('matches the start of a name, ignoring case', () {
      expect(suggestMedicines('ibu', commaSeparated: false), ['Ibuprofen']);
      expect(suggestMedicines('TYL', commaSeparated: false), ['Tylenol']);
    });

    test('offers nothing for empty text or a fully typed name', () {
      expect(suggestMedicines('', commaSeparated: false), isEmpty);
      expect(suggestMedicines('  ', commaSeparated: false), isEmpty);
      expect(suggestMedicines('Tylenol', commaSeparated: false), isEmpty);
    });

    test('matches later words after names that start with the text', () {
      expect(suggestMedicines('b12', commaSeparated: false), ['Vitamin B12']);
      final drops = suggestMedicines('d', commaSeparated: false, limit: 100);
      expect(drops.indexOf('Doxycycline'), lessThan(drops.indexOf('Eye drops')));
    });

    test('respects the limit', () {
      expect(suggestMedicines('a', commaSeparated: false, limit: 3).length, 3);
    });

    test('completes only the part after the last comma', () {
      expect(
        suggestMedicines('Tylenol, ibu', commaSeparated: true),
        ['Ibuprofen'],
      );
      expect(suggestMedicines('Tylenol, ', commaSeparated: true), isEmpty);
    });

    test('does not offer a name already in the list', () {
      expect(suggestMedicines('Tylenol, tyl', commaSeparated: true), isEmpty);
    });

    test('has no duplicate names', () {
      final lower = commonMedicines.map((e) => e.toLowerCase()).toList();
      expect(lower.toSet().length, lower.length);
    });
  });

  group('applyMedicine', () {
    test('replaces the whole text in a single field', () {
      expect(applyMedicine('ibu', 'Ibuprofen', commaSeparated: false),
          'Ibuprofen');
    });

    test('keeps the earlier names in a comma-separated field', () {
      expect(applyMedicine('ibu', 'Ibuprofen', commaSeparated: true),
          'Ibuprofen');
      expect(
        applyMedicine('Tylenol,ibu', 'Ibuprofen', commaSeparated: true),
        'Tylenol, Ibuprofen',
      );
    });
  });

  testWidgets('choosing a suggestion fills in the field', (tester) async {
    final controller = TextEditingController(text: 'Tylenol, ');
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MedicineAutocompleteField(
          controller: controller,
          commaSeparated: true,
          decoration: const InputDecoration(labelText: 'Medications'),
        ),
      ),
    ));

    await tester.enterText(find.byType(TextFormField), 'Tylenol, ibu');
    await tester.pumpAndSettle();
    expect(find.text('Ibuprofen'), findsOneWidget);

    await tester.tap(find.text('Ibuprofen'));
    await tester.pumpAndSettle();
    expect(controller.text, 'Tylenol, Ibuprofen');
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('a disabled field suggests nothing', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: MedicineAutocompleteField(
          controller: controller,
          enabled: false,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
      ),
    ));

    await tester.enterText(find.byType(TextFormField), 'ibu');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
  });
}
