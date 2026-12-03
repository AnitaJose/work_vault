// Read-only view of one entry (the right-hand pane).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import 'browser_controller.dart';
import 'clipboard_guard.dart';
import 'labels.dart';
import 'url_opener.dart';
import 'theme.dart';

const _mask = '••••••••'; // fixed length, so it doesn't hint at the real one

Future<void> copyText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(
        content: Text('Copied'), duration: Duration(milliseconds: 1500)));
}

/// Copies a password or key; it is cleared from the clipboard again later.
Future<void> copySecret(
    BuildContext context, ClipboardGuard guard, String text) async {
  await guard.copySecret(text);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(
            'Copied. Clipboard clears in ${guard.clearAfter.inSeconds} s.'),
        duration: const Duration(seconds: 3)));
}

class EntryDetail extends StatelessWidget {
  const EntryDetail({
    super.key,
    required this.entry,
    required this.controller,
    required this.clipboard,
    required this.openUrl,
    required this.onEdit,
    required this.onDelete,
  });
  final Entry entry;
  final BrowserController controller;
  final ClipboardGuard clipboard;
  final UrlOpener openUrl;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(typeIcon(e.type, controller.customTypeOf(e.customTypeId)),
                    color: grey),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(typeLabel(e.type, controller.customTypeOf(e.customTypeId)),
                        style: TextStyle(color: grey))),
                OutlinedButton.icon(
                  key: const Key('edit'),
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  key: const Key('delete'),
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Delete'),
                ),
              ]),
              const SizedBox(height: 4),
              SelectableText(e.title,
                  style: Theme.of(context).textTheme.headlineSmall),
              if (e.projectName != null || e.tags.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  if (e.projectName != null)
                    Chip(
                      avatar: const Icon(Icons.folder_outlined, size: 16),
                      label: Text(e.projectName!),
                    ),
                  for (final t in e.tags) Chip(label: Text('#$t')),
                ]),
              ],
              if (controller.customTypeOf(e.customTypeId) case final ct?)
                for (final f in ct.fields)
                  if (_has(e.fieldValues[f.id])) _customRow(context, f, e.fieldValues[f.id]!),
              if (_has(e.host))
                _ValueRow(label: 'Host', value: e.host!, mono: true),
              if (_has(e.url)) _urlRow(context, e),
              if (_has(e.symptom)) _TextBlock('Symptom', e.symptom!),
              if (_has(e.steps)) _TextBlock('Steps', e.steps!),
              if (e.logins.isNotEmpty) ...[
                _heading(context, 'Logins'),
                for (final l in e.logins)
                  _LoginCard(login: l, clipboard: clipboard),
              ],
              if (e.commands.isNotEmpty) ...[
                _heading(context, 'Commands'),
                for (final c in e.commands) _CommandBox(item: c),
              ],
              if (_has(e.body)) _TextBlock(_bodyLabel(e.type), e.body!),
              if (e.linkedEntryIds.isNotEmpty) ...[
                _heading(context, 'Linked entries'),
                Wrap(spacing: 8, children: [
                  for (final id in e.linkedEntryIds)
                    if (controller.titleOf(id) case final title?)
                      ActionChip(
                        key: Key('link-$id'),
                        avatar: const Icon(Icons.arrow_outward, size: 16),
                        label: Text(title),
                        onPressed: () => controller.openEntry(id),
                      ),
                ]),
              ],
              if (e.updatedAt != null) ...[
                const SizedBox(height: 24),
                Text('Updated ${_fmt(e.updatedAt!)}',
                    style: TextStyle(color: grey, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _open(BuildContext context, String raw) async {
    final uri = safeWebUri(raw);
    String? problem;
    if (uri == null) {
      problem = 'Only http and https links can be opened.';
    } else {
      try {
        if (!await openUrl(uri)) problem = 'Could not open the link.';
      } catch (_) {
        problem = 'Could not open the link.';
      }
    }
    if (problem != null && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  Widget _customRow(BuildContext context, CustomField f, String value) =>
      switch (f.kind) {
        FieldKind.text => _ValueRow(label: f.label, value: value),
        FieldKind.multiline => _TextBlock(f.label, value),
        FieldKind.url => _ValueRow(
            label: f.label,
            value: value,
            mono: true,
            extra: TextButton.icon(
              key: Key('open-url-${f.id}'),
              onPressed: () => _open(context, value),
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('Open'),
            ),
          ),
        FieldKind.secret => _SecretRow(
            fieldId: f.id!, label: f.label, value: value, clipboard: clipboard),
      };

  static bool _has(String? s) => s != null && s.trim().isNotEmpty;

  static String _bodyLabel(EntryType t) => switch (t) {
        EntryType.command => 'What it does',
        EntryType.link => 'Description',
        EntryType.note => 'Text',
        _ => 'Notes',
      };

  Widget _urlRow(BuildContext context, Entry e) => _ValueRow(
        label: e.type == EntryType.service ? 'Website' : 'URL',
        value: e.url!,
        mono: true,
        extra: e.type == EntryType.link
            ? TextButton.icon(
                key: const Key('open-url'),
                onPressed: () => _open(context, e.url!),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Open'),
              )
            : null,
      );

  static String _fmt(DateTime t) {
    final l = t.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}

Widget _heading(BuildContext context, String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall),
    );

class _TextBlock extends StatelessWidget {
  const _TextBlock(this.label, this.text);
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _heading(context, label),
          SelectableText(text),
        ],
      );
}

/// "Label  value  [extra]  [copy]" on one line.
class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.label,
    required this.value,
    this.mono = false,
    this.extra,
  });
  final String label;
  final String value;
  final bool mono;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        SizedBox(width: 80, child: Text(label, style: TextStyle(color: grey))),
        Expanded(
          child: SelectableText(value,
              style: mono ? const TextStyle(fontFamily: monoFont) : null),
        ),
        ?extra,
        IconButton(
          tooltip: 'Copy $label',
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => copyText(context, value),
        ),
      ]),
    );
  }
}

/// A custom secret field: masked by default, copy clears the clipboard later.
class _SecretRow extends StatefulWidget {
  const _SecretRow({
    required this.fieldId,
    required this.label,
    required this.value,
    required this.clipboard,
  });
  final int fieldId;
  final String label;
  final String value;
  final ClipboardGuard clipboard;

  @override
  State<_SecretRow> createState() => _SecretRowState();
}

class _SecretRowState extends State<_SecretRow> {
  bool _show = false;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(children: [
        SizedBox(
            width: 80, child: Text(widget.label, style: TextStyle(color: grey))),
        Expanded(
          child: Text(_show ? widget.value : _mask,
              style: const TextStyle(fontFamily: monoFont)),
        ),
        IconButton(
          key: Key('copy-secret-field-${widget.fieldId}'),
          tooltip: 'Copy ${widget.label}',
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => copySecret(context, widget.clipboard, widget.value),
        ),
        IconButton(
          key: Key('reveal-field-${widget.fieldId}'),
          tooltip: _show ? 'Hide ${widget.label}' : 'Show ${widget.label}',
          icon: Icon(
              _show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              size: 18),
          onPressed: () => setState(() => _show = !_show),
        ),
      ]),
    );
  }
}

class _CommandBox extends StatelessWidget {
  const _CommandBox({required this.item});
  final CommandItem item;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          decoration: BoxDecoration(
            color: sidebarColor,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (item.label != null && item.label!.isNotEmpty)
                  Text(item.label!,
                      style: Theme.of(context).textTheme.labelSmall),
                SelectableText(item.command,
                    style: const TextStyle(fontFamily: monoFont)),
              ]),
            ),
            IconButton(
              tooltip: 'Copy command',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () => copyText(context, item.command),
            ),
          ]),
        ),
      );
}

class _LoginCard extends StatefulWidget {
  const _LoginCard({required this.login, required this.clipboard});
  final Login login;
  final ClipboardGuard clipboard;

  @override
  State<_LoginCard> createState() => _LoginCardState();
}

class _LoginCardState extends State<_LoginCard> {
  bool _show = false; // passwords are masked by default

  @override
  Widget build(BuildContext context) {
    final l = widget.login;
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    final hasSecret = l.secret != null && l.secret!.isNotEmpty;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.label, style: Theme.of(context).textTheme.titleSmall),
          if (l.username != null && l.username!.isNotEmpty)
            _line(context, 'User', SelectableText(l.username!,
                style: const TextStyle(fontFamily: monoFont)),
                copy: l.username),
          if (hasSecret)
            _line(
              context,
              'Password',
              Text(_show ? l.secret! : _mask,
                  style: const TextStyle(fontFamily: monoFont)),
              reveal: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  key: Key('copy-secret-${l.id}'),
                  tooltip: 'Copy password',
                  icon: const Icon(Icons.copy, size: 18),
                  onPressed: () =>
                      copySecret(context, widget.clipboard, l.secret!),
                ),
                IconButton(
                key: Key('reveal-${l.id}'),
                tooltip: _show ? 'Hide password' : 'Show password',
                icon: Icon(
                    _show ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                    size: 18),
                onPressed: () => setState(() => _show = !_show),
              ),
              ]),
            ),
          if (l.remark != null && l.remark!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Text(l.remark!, style: TextStyle(color: grey)),
            ),
        ]),
      ),
    );
  }

  Widget _line(BuildContext context, String label, Widget value,
      {String? copy, Widget? reveal}) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(children: [
      SizedBox(width: 80, child: Text(label, style: TextStyle(color: grey))),
      Expanded(child: value),
      ?reveal,
      if (copy != null)
        IconButton(
          tooltip: 'Copy $label',
          icon: const Icon(Icons.copy, size: 18),
          onPressed: () => copyText(context, copy),
        ),
    ]);
  }
}
