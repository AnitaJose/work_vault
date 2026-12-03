// The dialog for creating, editing and deleting a custom entry type.
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/vault_repository.dart';
import 'browser_controller.dart';
import 'labels.dart';

/// Opens the editor. Pass [type] to edit an existing one, or nothing to
/// create a new one.
Future<void> showTypeEditor(
  BuildContext context,
  BrowserController controller, {
  CustomType? type,
}) =>
    showDialog<void>(
      context: context,
      // A stray click outside must not throw away what was typed.
      barrierDismissible: false,
      builder: (_) => _TypeEditor(controller: controller, type: type),
    );

/// One field row being edited. [id] is null for a field added in this dialog.
class _FieldDraft {
  _FieldDraft({this.id, String label = '', this.kind = FieldKind.text})
      : label = TextEditingController(text: label);
  final int? id;
  final TextEditingController label;
  FieldKind kind;
}

class _TypeEditor extends StatefulWidget {
  const _TypeEditor({required this.controller, this.type});
  final BrowserController controller;
  final CustomType? type;

  @override
  State<_TypeEditor> createState() => _TypeEditorState();
}

class _TypeEditorState extends State<_TypeEditor> {
  late final TextEditingController _name;
  late String _icon;
  final _fields = <_FieldDraft>[];
  String? _error;

  bool get _editing => widget.type != null;

  @override
  void initState() {
    super.initState();
    final t = widget.type;
    _name = TextEditingController(text: t?.name);
    _icon = t?.icon ?? 'article';
    for (final f in t?.fields ?? const <CustomField>[]) {
      _fields.add(_FieldDraft(id: f.id, label: f.label, kind: f.kind));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    for (final f in _fields) {
      f.label.dispose();
    }
    super.dispose();
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            key: const Key('confirm-no'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-yes'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  Future<void> _save() async {
    final c = widget.controller;
    // Fields that existed but were taken out lose their saved values.
    final keptIds = {for (final f in _fields) f.id};
    var lostValues = 0;
    final removed = <String>[];
    for (final f in widget.type?.fields ?? const <CustomField>[]) {
      if (keptIds.contains(f.id)) continue;
      final n = c.countFieldValues(f.id!);
      if (n > 0) {
        lostValues += n;
        removed.add(f.label);
      }
    }
    if (lostValues > 0 &&
        !await _confirm(
          'Remove ${removed.join(', ')}?',
          'Saved values in $lostValues '
              '${lostValues == 1 ? 'entry' : 'entries'} will be deleted. '
              'This cannot be undone.',
          'Remove',
        )) {
      return;
    }
    try {
      final id = c.saveCustomType(CustomType(
        id: widget.type?.id,
        name: _name.text,
        icon: _icon,
        fields: [
          for (final f in _fields)
            CustomField(id: f.id, label: f.label.text, kind: f.kind),
        ],
      ));
      if (!_editing) c.showCustomType(id);
      if (mounted) Navigator.pop(context);
    } on CustomTypeException catch (e) {
      setState(() => _error = e.message);
    }
  }

  Future<void> _delete() async {
    final t = widget.type!;
    if (!await _confirm(
      'Delete "${t.name}"?',
      'The type and its fields are removed. A type that still has entries '
          'cannot be deleted.',
      'Delete',
    )) {
      return;
    }
    try {
      widget.controller.deleteCustomType(t.id!);
      if (mounted) Navigator.pop(context);
    } on CustomTypeException catch (e) {
      setState(() => _error = e.message);
    }
  }

  void _move(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _fields.length) return;
    setState(() => _fields.insert(j, _fields.removeAt(i)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(_editing ? 'Edit type' : 'New type'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const Key('type-name'),
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 16),
              Text('Icon', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              Wrap(spacing: 4, runSpacing: 4, children: [
                for (final e in customIcons.entries)
                  IconButton(
                    key: Key('type-icon-${e.key}'),
                    tooltip: e.key.replaceAll('_', ' '),
                    isSelected: _icon == e.key,
                    icon: Icon(e.value),
                    onPressed: () => setState(() => _icon = e.key),
                  ),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(
                  child: Text('Fields',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
                TextButton.icon(
                  key: const Key('add-field'),
                  onPressed: () => setState(() => _fields.add(_FieldDraft())),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add field'),
                ),
              ]),
              if (_fields.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No fields yet. Every entry still has a title, notes, '
                    'project and tags.',
                  ),
                ),
              for (var i = 0; i < _fields.length; i++) _fieldRow(i),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    key: const Key('type-error'),
                    style: TextStyle(color: scheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (_editing)
          TextButton(
            key: const Key('delete-type'),
            onPressed: _delete,
            style: TextButton.styleFrom(foregroundColor: scheme.error),
            child: const Text('Delete type'),
          ),
        TextButton(
          key: const Key('cancel-type'),
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('save-type'),
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }

  Widget _fieldRow(int i) {
    final f = _fields[i];
    return Padding(
      key: ObjectKey(f),
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        Expanded(
          child: TextField(
            key: Key('type-field-$i-label'),
            controller: f.label,
            decoration: const InputDecoration(
                labelText: 'Field name', isDense: true),
          ),
        ),
        const SizedBox(width: 8),
        DropdownButton<FieldKind>(
          key: Key('type-field-$i-kind'),
          value: f.kind,
          items: [
            for (final k in FieldKind.values)
              DropdownMenuItem(value: k, child: Text(fieldKindLabel(k))),
          ],
          onChanged: (k) => setState(() => f.kind = k ?? f.kind),
        ),
        IconButton(
          key: Key('type-field-$i-up'),
          tooltip: 'Move up',
          icon: const Icon(Icons.arrow_upward, size: 18),
          onPressed: i == 0 ? null : () => _move(i, -1),
        ),
        IconButton(
          key: Key('type-field-$i-down'),
          tooltip: 'Move down',
          icon: const Icon(Icons.arrow_downward, size: 18),
          onPressed: i == _fields.length - 1 ? null : () => _move(i, 1),
        ),
        IconButton(
          key: Key('type-field-$i-remove'),
          tooltip: 'Remove field',
          icon: const Icon(Icons.close, size: 18),
          onPressed: () => setState(() => _fields.removeAt(i).label.dispose()),
        ),
      ]),
    );
  }
}
