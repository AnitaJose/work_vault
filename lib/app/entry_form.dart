// The add / edit form (shown in the right-hand pane).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'browser_controller.dart';
import 'labels.dart';
import 'shortcuts.dart';
import 'theme.dart';

Future<bool> confirmDiscard(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Discard changes?'),
      content: const Text('You have unsaved changes.'),
      actions: [
        TextButton(
          key: const Key('keep-editing'),
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          key: const Key('discard'),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Discard'),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// One login row being edited.
class _LoginDraft {
  _LoginDraft(VoidCallback touch, [Login? l])
      : label = _tc(l?.label, touch),
        username = _tc(l?.username, touch),
        secret = _tc(l?.secret, touch),
        remark = _tc(l?.remark, touch),
        // Multi-line secrets are keys.
        isKey = (l?.secret ?? '').contains('\n');

  final TextEditingController label, username, secret, remark;
  bool isKey;
  bool show = false; // secrets are hidden by default

  bool get isEmpty =>
      label.text.isEmpty &&
      username.text.isEmpty &&
      secret.text.isEmpty &&
      remark.text.isEmpty;

  void dispose() {
    label.dispose();
    username.dispose();
    secret.dispose();
    remark.dispose();
  }
}

class _CommandDraft {
  _CommandDraft(VoidCallback touch, [CommandItem? c])
      : label = _tc(c?.label, touch),
        command = _tc(c?.command, touch);

  final TextEditingController label, command;

  bool get isEmpty => label.text.isEmpty && command.text.isEmpty;

  void dispose() {
    label.dispose();
    command.dispose();
  }
}

/// One custom field's value being edited.
class _ValueDraft {
  _ValueDraft(VoidCallback touch, String? text)
      : controller = _tc(text, touch);
  final TextEditingController controller;
  bool show = false; // secret values are hidden by default
}

TextEditingController _tc(String? text, VoidCallback touch) =>
    TextEditingController(text: text)..addListener(touch);

String? _n(String s) => s.trim().isEmpty ? null : s.trim();

class EntryForm extends StatefulWidget {
  const EntryForm({
    super.key,
    required this.controller,
    this.entry,
    required this.initialType,
    this.initialProject,
    this.initialCustomTypeId,
    required this.onSaved,
    required this.onCancel,
    required this.onDirty,
  });

  final BrowserController controller;

  /// The entry being edited, or null for a new one.
  final Entry? entry;
  final EntryType initialType;
  final String? initialProject;

  /// Which custom type a new entry starts as (when [initialType] is custom).
  final int? initialCustomTypeId;
  final VoidCallback onSaved;
  final VoidCallback onCancel;
  final ValueChanged<bool> onDirty;

  @override
  State<EntryForm> createState() => _EntryFormState();
}

class _EntryFormState extends State<EntryForm> {
  final _formKey = GlobalKey<FormState>();
  late EntryType _type;
  late final TextEditingController _title,
      _host,
      _url,
      _symptom,
      _steps,
      _body,
      _project,
      _tags;
  final _logins = <_LoginDraft>[];
  final _commands = <_CommandDraft>[];
  int? _linkedId;
  int? _customTypeId;
  final _values = <int, _ValueDraft>{}; // custom field id -> value being edited
  bool _dirty = false;
  String? _saveError;

  bool get _editing => widget.entry != null;

  void _touch() {
    if (!_dirty) {
      _dirty = true;
      widget.onDirty(true);
    }
  }

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _type = e?.type ?? widget.initialType;
    _customTypeId = e?.customTypeId ??
        (_type == EntryType.custom ? widget.initialCustomTypeId : null);
    _title = _tc(e?.title, _touch);
    _host = _tc(e?.host, _touch);
    _url = _tc(e?.url, _touch);
    _symptom = _tc(e?.symptom, _touch);
    _steps = _tc(e?.steps, _touch);
    _body = _tc(e?.body, _touch);
    _project = _tc(e?.projectName ?? widget.initialProject, _touch);
    _tags = _tc(e?.tags.join(', '), _touch);
    if (e != null) {
      _logins.addAll(e.logins.map((l) => _LoginDraft(_touch, l)));
      _commands.addAll(e.commands.map((c) => _CommandDraft(_touch, c)));
      _linkedId = e.linkedEntryIds.isEmpty ? null : e.linkedEntryIds.first;
    }
    _fixCommandRows();
  }

  @override
  void dispose() {
    for (final c in [_title, _host, _url, _symptom, _steps, _body, _project, _tags]) {
      c.dispose();
    }
    for (final l in _logins) {
      l.dispose();
    }
    for (final c in _commands) {
      c.dispose();
    }
    for (final v in _values.values) {
      v.controller.dispose();
    }
    super.dispose();
  }

  /// A command entry has exactly one command row; other types start with none.
  void _fixCommandRows() {
    if (_type == EntryType.command) {
      if (_commands.isEmpty) _commands.add(_CommandDraft(_touch));
      while (_commands.length > 1) {
        _commands.removeLast().dispose();
      }
    } else {
      _commands.removeWhere((c) {
        if (!c.isEmpty) return false;
        c.dispose();
        return true;
      });
    }
  }

  CustomType? get _customType =>
      _type == EntryType.custom ? widget.controller.customTypeOf(_customTypeId) : null;

  /// The draft for a custom field, created on first use (with the saved value
  /// when editing).
  _ValueDraft _draft(int fieldId) => _values.putIfAbsent(
      fieldId, () => _ValueDraft(_touch, widget.entry?.fieldValues[fieldId]));

  bool get _hasHost => _type == EntryType.server;
  bool get _hasUrl =>
      _type == EntryType.server ||
      _type == EntryType.service ||
      _type == EntryType.link;
  bool get _hasLogins =>
      _type == EntryType.server || _type == EntryType.service;
  bool get _isErrorFix => _type == EntryType.errorFix;
  bool get _hasCommands =>
      _type == EntryType.errorFix || _type == EntryType.command;

  String get _bodyLabel => switch (_type) {
        EntryType.command => 'What it does / notes',
        EntryType.link => 'Description',
        EntryType.note => 'Text',
        _ => 'Notes',
      };

  Entry _build() {
    final t = _type;
    return Entry(
      id: widget.entry?.id,
      type: t,
      title: _title.text.trim(),
      projectName: _n(_project.text),
      host: _hasHost ? _n(_host.text) : null,
      url: _hasUrl ? _n(_url.text) : null,
      symptom: _isErrorFix ? _n(_symptom.text) : null,
      steps: _isErrorFix ? _n(_steps.text) : null,
      body: _n(_body.text),
      tags: [
        for (final x in _tags.text.split(','))
          if (x.trim().isNotEmpty) x.trim(),
      ],
      logins: _hasLogins
          ? [
              for (final l in _logins)
                Login(
                  label: l.label.text.trim(),
                  username: _n(l.username.text),
                  secret: l.secret.text.isEmpty ? null : l.secret.text,
                  remark: _n(l.remark.text),
                ),
            ]
          : const [],
      commands: _hasCommands
          ? [
              for (final c in _commands)
                CommandItem(
                    label: _n(c.label.text), command: c.command.text.trim()),
            ]
          : const [],
      linkedEntryIds: _isErrorFix && _linkedId != null ? [_linkedId!] : const [],
      customTypeId: t == EntryType.custom ? _customTypeId : null,
      fieldValues: {
        for (final f in _customType?.fields ?? const <CustomField>[])
          if (_draft(f.id!).controller.text.isNotEmpty)
            f.id!: f.kind == FieldKind.secret
                ? _draft(f.id!).controller.text // secrets are kept exactly
                : _draft(f.id!).controller.text.trim(),
      },
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) {
      setState(() => _saveError = 'Please fix the highlighted fields.');
      return;
    }
    try {
      widget.controller.save(_build());
    } catch (_) {
      // Generic on purpose: never echo field contents (they may hold secrets).
      setState(() => _saveError = 'Could not save the entry.');
      return;
    }
    widget.onSaved();
  }

  Future<void> _cancel() async {
    if (_dirty && !await confirmDiscard(context)) return;
    widget.onCancel();
  }

  void _setType(EntryType t, {int? customTypeId}) {
    setState(() {
      _type = t;
      _customTypeId = t == EntryType.custom ? customTypeId : null;
      _fixCommandRows();
    });
    _touch();
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  Widget _field(
    Key key,
    TextEditingController c,
    String label, {
    bool mono = false,
    int lines = 1,
    String? Function(String?)? validator,
  }) =>
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: TextFormField(
          key: key,
          controller: c,
          validator: validator,
          minLines: lines,
          maxLines: lines == 1 ? 1 : lines + 4,
          style: mono ? const TextStyle(fontFamily: monoFont) : null,
          decoration: InputDecoration(labelText: label, alignLabelWithHint: true),
        ),
      );

  Widget _heading(String text, {Widget? trailing}) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 4),
        child: Row(children: [
          Expanded(child: Text(text, style: Theme.of(context).textTheme.titleSmall)),
          ?trailing,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final scheme = Theme.of(context).colorScheme;
    return CallbackShortcuts(
      bindings: {
        primaryShortcut(LogicalKeyboardKey.keyS): _save,
      },
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      _editing
                          ? 'Edit ${typeLabel(_type, _customType).toLowerCase()}'
                          : 'New entry',
                      style: Theme.of(context).textTheme.headlineSmall),
                  const SizedBox(height: 12),
                  if (_editing)
                    // The type is fixed once saved (see plan): delete and
                    // recreate to change it.
                    Row(children: [
                      Icon(typeIcon(_type, _customType), size: 18),
                      const SizedBox(width: 6),
                      Text(typeLabel(_type, _customType)),
                    ])
                  else
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final t in builtInTypes)
                        ChoiceChip(
                          key: Key('type-${t.dbName}'),
                          avatar: Icon(typeIcon(t), size: 16),
                          label: Text(typeLabel(t)),
                          selected: _type == t,
                          onSelected: (_) => _setType(t),
                        ),
                      for (final ct in c.customTypes)
                        ChoiceChip(
                          key: Key('type-custom-${ct.id}'),
                          avatar: Icon(customIcon(ct.icon), size: 16),
                          label: Text(ct.name),
                          selected:
                              _type == EntryType.custom && _customTypeId == ct.id,
                          onSelected: (_) =>
                              _setType(EntryType.custom, customTypeId: ct.id),
                        ),
                    ]),
                  _field(const Key('title'), _title, 'Title', validator: _required),
                  if (_hasHost)
                    _field(const Key('host'), _host, 'Host', mono: true),
                  if (_hasUrl)
                    _field(
                      const Key('url'),
                      _url,
                      _type == EntryType.service ? 'Website' : 'URL',
                      mono: true,
                      validator: _type == EntryType.link ? _required : null,
                    ),
                  if (_isErrorFix) ...[
                    _field(const Key('symptom'), _symptom, 'Symptom', lines: 2),
                    _field(const Key('steps'), _steps, 'Steps', lines: 3),
                  ],
                  if (_customType case final ct?) _customFields(ct),
                  if (_hasLogins) _loginsSection(),
                  if (_hasCommands) _commandsSection(),
                  if (_isErrorFix) _linkedSection(c),
                  _field(const Key('body'), _body, _bodyLabel, lines: 3),
                  _heading('Organise (optional)'),
                  _field(const Key('project'), _project, 'Project'),
                  _suggestions(
                    [for (final p in c.projects) p.name],
                    (name) => setState(() {
                      _project.text = name;
                    }),
                  ),
                  _field(const Key('tags'), _tags, 'Tags (comma separated)'),
                  _suggestions(c.repo.listTags(), (tag) {
                    final have = _tags.text
                        .split(',')
                        .map((x) => x.trim().toLowerCase())
                        .toSet();
                    if (have.contains(tag.toLowerCase())) return;
                    final cur = _tags.text.trim();
                    setState(() {
                      _tags.text = cur.isEmpty
                          ? tag
                          : '${cur.endsWith(',') ? cur : '$cur,'} $tag';
                    });
                  }),
                  if (_saveError != null) ...[
                    const SizedBox(height: 16),
                    Text(_saveError!,
                        key: const Key('save-error'),
                        style: TextStyle(color: scheme.error)),
                  ],
                  const SizedBox(height: 24),
                  Row(children: [
                    FilledButton(
                      key: const Key('save'),
                      onPressed: _save,
                      child: const Text('Save'),
                    ),
                    const SizedBox(width: 12),
                    TextButton(
                      key: const Key('cancel'),
                      onPressed: _cancel,
                      child: const Text('Cancel'),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _suggestions(List<String> names, void Function(String) onTap) {
    if (names.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 6, runSpacing: 4, children: [
        for (final n in names)
          ActionChip(
            key: Key('suggest-$n'),
            label: Text(n),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              onTap(n);
              _touch();
            },
          ),
      ]),
    );
  }

  Widget _customFields(CustomType ct) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final f in ct.fields) _customField(f)],
      );

  Widget _customField(CustomField f) {
    final d = _draft(f.id!);
    final key = Key('custom-${f.id}');
    return switch (f.kind) {
      FieldKind.text => _field(key, d.controller, f.label),
      FieldKind.multiline => _field(key, d.controller, f.label, lines: 3),
      FieldKind.url => _field(key, d.controller, f.label, mono: true),
      FieldKind.secret => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: TextFormField(
            key: key,
            controller: d.controller,
            obscureText: !d.show,
            enableSuggestions: false,
            autocorrect: false,
            minLines: 1,
            maxLines: d.show ? 6 : 1,
            style: const TextStyle(fontFamily: monoFont),
            decoration: InputDecoration(
              labelText: f.label,
              alignLabelWithHint: true,
              suffixIcon: IconButton(
                key: Key('custom-${f.id}-show'),
                tooltip: d.show ? 'Hide secret' : 'Show secret',
                icon: Icon(d.show
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined),
                onPressed: () => setState(() => d.show = !d.show),
              ),
            ),
          ),
        ),
    };
  }

  Widget _linkedSection(BrowserController c) {
    final servers = c.repo.listEntries(type: EntryType.server);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DropdownButtonFormField<int?>(
        key: const Key('linked'),
        initialValue: servers.any((s) => s.id == _linkedId) ? _linkedId : null,
        decoration: const InputDecoration(labelText: 'Linked server'),
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('None')),
          for (final s in servers)
            DropdownMenuItem<int?>(value: s.id, child: Text(s.title)),
        ],
        onChanged: (v) {
          setState(() => _linkedId = v);
          _touch();
        },
      ),
    );
  }

  Widget _commandsSection() {
    final single = _type == EntryType.command;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (!single)
        _heading('Commands',
            trailing: TextButton.icon(
              key: const Key('add-command'),
              onPressed: () {
                setState(() => _commands.add(_CommandDraft(_touch)));
                _touch();
              },
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Add command'),
            )),
      for (var i = 0; i < _commands.length; i++)
        KeyedSubtree(
          key: ObjectKey(_commands[i]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!single)
              _field(Key('command-$i-label'), _commands[i].label, 'Label (optional)'),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: _field(
                  Key('command-$i-text'),
                  _commands[i].command,
                  'Command',
                  mono: true,
                  lines: single ? 2 : 1,
                  validator: _required,
                ),
              ),
              if (!single)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: IconButton(
                    key: Key('remove-command-$i'),
                    tooltip: 'Remove command',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      setState(() => _commands.removeAt(i).dispose());
                      _touch();
                    },
                  ),
                ),
            ]),
          ]),
        ),
    ]);
  }

  Widget _loginsSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _heading('Logins',
          trailing: TextButton.icon(
            key: const Key('add-login'),
            onPressed: () {
              setState(() => _logins.add(_LoginDraft(_touch)));
              _touch();
            },
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Add login'),
          )),
      for (var i = 0; i < _logins.length; i++)
        KeyedSubtree(key: ObjectKey(_logins[i]), child: _loginCard(i)),
    ]);
  }

  Widget _loginCard(int i) {
    final l = _logins[i];
    return Card(
      margin: const EdgeInsets.only(top: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 4, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: _field(Key('login-$i-label'), l.label, 'Label (e.g. root)',
                  validator: _required),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _field(Key('login-$i-username'), l.username, 'Username',
                  mono: true),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: IconButton(
                key: Key('remove-login-$i'),
                tooltip: 'Remove login',
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() => _logins.removeAt(i).dispose());
                  _touch();
                },
              ),
            ),
          ]),
          _secretField(i, l),
          Row(children: [
            Switch(
              key: Key('login-$i-iskey'),
              value: l.isKey,
              onChanged: (v) => setState(() {
                l.isKey = v;
                // An empty key box opens visible so it can be pasted into.
                l.show = v && l.secret.text.isEmpty;
              }),
            ),
            const Text('This is a key (multi-line)'),
          ]),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: _field(Key('login-$i-remark'), l.remark, 'Remark'),
          ),
        ]),
      ),
    );
  }

  Widget _secretField(int i, _LoginDraft l) {
    final toggle = IconButton(
      key: Key('login-$i-show'),
      tooltip: l.show ? 'Hide secret' : 'Show secret',
      icon: Icon(l.show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
      onPressed: () => setState(() => l.show = !l.show),
    );
    // A hidden field can only be single-line, so a hidden key shows a fixed
    // mask instead and becomes editable (multi-line) once shown.
    final hiddenKey = l.isKey && !l.show;
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: 8),
      child: hiddenKey
          ? InputDecorator(
              key: Key('login-$i-secret-hidden'),
              decoration: InputDecoration(
                labelText: 'Key',
                suffixIcon: toggle,
              ),
              child: Text(l.secret.text.isEmpty ? '' : '••••••••'),
            )
          : TextFormField(
              key: Key('login-$i-secret'),
              controller: l.secret,
              obscureText: !l.isKey && !l.show,
              enableSuggestions: false,
              autocorrect: false,
              minLines: l.isKey ? 3 : 1,
              maxLines: l.isKey ? 8 : 1,
              style: const TextStyle(fontFamily: monoFont),
              decoration: InputDecoration(
                labelText: l.isKey ? 'Key' : 'Password',
                alignLabelWithHint: true,
                suffixIcon: toggle,
              ),
            ),
    );
  }
}
