import 'package:flutter/material.dart';

import '../data/common_medicines.dart';

/// A text field that suggests common medicine names while typing. With
/// [commaSeparated], it completes the name after the last comma and keeps the
/// ones before it. Set [enabled] to false for a plain field with no
/// suggestions.
class MedicineAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final InputDecoration decoration;
  final bool commaSeparated;
  final bool enabled;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final FormFieldValidator<String>? validator;

  const MedicineAutocompleteField({
    super.key,
    required this.controller,
    required this.decoration,
    this.commaSeparated = false,
    this.enabled = true,
    this.textCapitalization = TextCapitalization.words,
    this.textInputAction,
    this.validator,
  });

  @override
  State<MedicineAutocompleteField> createState() =>
      _MedicineAutocompleteFieldState();
}

class _MedicineAutocompleteFieldState extends State<MedicineAutocompleteField> {
  final _focusNode = FocusNode();

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => RawAutocomplete<String>(
        textEditingController: widget.controller,
        focusNode: _focusNode,
        optionsBuilder: (value) => widget.enabled
            ? suggestMedicines(
                value.text,
                commaSeparated: widget.commaSeparated,
              )
            : const <String>[],
        // Called with the text as it was before the choice, so earlier
        // comma-separated names are kept.
        displayStringForOption: (option) => applyMedicine(
          widget.controller.text,
          option,
          commaSeparated: widget.commaSeparated,
        ),
        fieldViewBuilder: (context, controller, focusNode, onSubmitted) =>
            TextFormField(
          controller: controller,
          focusNode: focusNode,
          textCapitalization: widget.textCapitalization,
          textInputAction: widget.textInputAction,
          decoration: widget.decoration,
          validator: widget.validator,
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth,
                maxHeight: 240,
              ),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: [
                  for (final option in options)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.medication_outlined),
                      title: Text(option),
                      onTap: () => onSelected(option),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
