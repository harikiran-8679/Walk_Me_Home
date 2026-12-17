import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/models/guardian.dart';

/// Opens the add/edit guardian form. Returns null when the user cancels.
Future<Guardian?> showGuardianFormSheet(
  BuildContext context, {
  Guardian? existing,
}) {
  return showModalBottomSheet<Guardian>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _GuardianFormSheet(existing: existing),
  );
}

class _GuardianFormSheet extends StatefulWidget {
  const _GuardianFormSheet({this.existing});

  final Guardian? existing;

  @override
  State<_GuardianFormSheet> createState() => _GuardianFormSheetState();
}

class _GuardianFormSheetState extends State<_GuardianFormSheet> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _phoneController;
  late String _relation;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _phoneController = TextEditingController(text: existing?.phone ?? '');
    _relation = existing?.relation ?? AppConstants.relationOptions.first;
    if (!AppConstants.relationOptions.contains(_relation)) {
      _relation = 'Other';
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _save() {
    if (_formKey.currentState?.validate() != true) return;
    final draft = Guardian(
      id: widget.existing?.id ?? '',
      name: _nameController.text.trim(),
      phone: _phoneController.text.trim(),
      relation: _relation,
      canSeeLocation: widget.existing?.canSeeLocation ?? true,
    );
    Navigator.of(context).pop(draft);
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existing != null;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                isEditing ? 'Edit guardian' : 'Add guardian',
                style: textTheme.headlineSmall,
              ),
              const SizedBox(height: 4),
              Text(
                'This person receives simulated alerts. Nothing is really sent.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'For example, Amma',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                  counterText: '',
                ),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Enter a name';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _phoneController,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: 'Phone number',
                  hintText: '+91 90000 00001',
                  prefixIcon: Icon(Icons.phone_outlined),
                  helperText: 'Demo only. No SMS or call is sent.',
                ),
                validator: (value) {
                  final digits = (value ?? '').replaceAll(
                    RegExp(r'[^0-9]'),
                    '',
                  );
                  if (digits.length < 10 || digits.length > 15) {
                    return 'Enter 10 to 15 digits';
                  }
                  return null;
                },
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _relation,
                decoration: const InputDecoration(
                  labelText: 'Relation',
                  prefixIcon: Icon(Icons.favorite_border_rounded),
                ),
                items: [
                  for (final option in AppConstants.relationOptions)
                    DropdownMenuItem(value: option, child: Text(option)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _relation = value);
                },
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _save,
                child: Text(isEditing ? 'Save changes' : 'Add guardian'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
