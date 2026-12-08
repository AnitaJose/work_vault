// The unlocked window: sidebar | results | detail.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/vault_repository.dart';
import 'backup_dialog.dart';
import 'browser_controller.dart';
import 'clipboard_guard.dart';
import 'demo_data.dart';
import 'entry_detail.dart';
import 'entry_form.dart';
import 'labels.dart';
import 'shortcuts.dart';
import 'type_editor.dart';
import 'theme.dart';
import 'url_opener.dart';
import 'vault_session.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.session,
    required this.clipboard,
    required this.openUrl,
    this.seedDemo = false,
  });
  final VaultSession session;
  final ClipboardGuard clipboard;
  final UrlOpener openUrl;
  final bool seedDemo;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

/// A request to show the form: edit [entry], or create a new one.
class _FormRequest {
  const _FormRequest(
      {this.entry, required this.type, this.customTypeId, this.project});
  final Entry? entry;
  final EntryType type;
  final int? customTypeId;
  final String? project;
}

class _HomeScreenState extends State<HomeScreen> {
  late final BrowserController _c;
  final _searchFocus = FocusNode();
  final _searchText = TextEditingController();
  Timer? _debounce;
  _FormRequest? _form; // non-null while the add/edit form is showing
  bool _dirty = false; // does the form have unsaved changes?

  @override
  void initState() {
    super.initState();
    final repo = VaultRepository(widget.session.vault!.db);
    if (widget.seedDemo) seedDemoData(repo);
    _c = BrowserController(repo);
    _c.addListener(_syncSearchBox);
  }

  // If the controller cleared the search (e.g. jumping to a linked entry),
  // clear the box too.
  void _syncSearchBox() {
    if (_c.query.isEmpty &&
        _searchText.text.isNotEmpty &&
        _debounce?.isActive != true) {
      _searchText.clear();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _c.dispose();
    _searchFocus.dispose();
    _searchText.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () => _c.setQuery(text));
  }

  void _focusSearch() {
    _searchFocus.requestFocus();
    _searchText.selection =
        TextSelection(baseOffset: 0, extentOffset: _searchText.text.length);
  }

  /// If the form has unsaved changes, ask before throwing them away.
  Future<bool> _confirmLeave() async {
    if (_form == null || !_dirty) return true;
    final ok = await confirmDiscard(context);
    return ok && mounted;
  }

  void _closeForm() => setState(() {
        _form = null;
        _dirty = false;
      });

  Future<void> _openForm({Entry? entry}) async {
    if (!await _confirmLeave()) return;
    setState(() {
      _dirty = false;
      _form = _FormRequest(
        entry: entry,
        type: entry?.type ??
            (_c.customTypeId != null
                ? EntryType.custom
                : _c.type ?? EntryType.server),
        customTypeId: entry?.customTypeId ?? _c.customTypeId,
        project: entry?.projectName ?? _c.project,
      );
    });
  }

  Future<void> _selectEntry(int id) async {
    if (!await _confirmLeave()) return;
    _closeForm();
    _c.select(id);
  }

  Future<void> _delete(Entry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${e.title}"?'),
        content: const Text(
            'This also removes its logins and commands. It cannot be undone.'),
        actions: [
          TextButton(
            key: const Key('cancel-delete'),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm-delete'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) _c.deleteEntry(e.id!);
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        primaryShortcut(LogicalKeyboardKey.keyK): _focusSearch,
        primaryShortcut(LogicalKeyboardKey.keyN): _openForm,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          body: ListenableBuilder(
            listenable: _c,
            builder: (context, _) => Row(children: [
              SizedBox(width: 220, child: _Sidebar(c: _c, session: widget.session)),
              const VerticalDivider(width: 1),
              SizedBox(
                width: 320,
                child: _ResultsPane(
                  c: _c,
                  searchFocus: _searchFocus,
                  searchText: _searchText,
                  onChanged: _onSearchChanged,
                  onSelect: _selectEntry,
                  onNew: _openForm,
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: _form != null
                    ? EntryForm(
                        key: ObjectKey(_form),
                        controller: _c,
                        entry: _form!.entry,
                        initialType: _form!.type,
                        initialProject: _form!.project,
                        initialCustomTypeId: _form!.customTypeId,
                        onSaved: _closeForm,
                        onCancel: _closeForm,
                        onDirty: (v) => _dirty = v,
                      )
                    : _c.selected == null
                        ? const Center(child: Text('Select an entry'))
                        : EntryDetail(
                            key: ValueKey(_c.selected!.id),
                            entry: _c.selected!,
                            controller: _c,
                            clipboard: widget.clipboard,
                            openUrl: widget.openUrl,
                            onEdit: () => _openForm(entry: _c.selected),
                            onDelete: () => _delete(_c.selected!),
                          ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.c, required this.session});
  final BrowserController c;
  final VaultSession session;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: sidebarColor,
      child: Column(children: [
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
            _item(context, 'All', Icons.all_inbox_outlined, c.isAll, c.showAll),
            for (final t in builtInTypes)
              _item(context, typeLabelPlural(t), typeIcon(t),
                  c.type == t && !c.isSearching, () => c.showType(t)),
            for (final t in c.customTypes)
              _item(context, t.name, customIcon(t.icon),
                  c.customTypeId == t.id && !c.isSearching,
                  () => c.showCustomType(t.id!),
                  key: Key('custom-type-${t.id}'),
                  trailing: IconButton(
                    key: Key('edit-type-${t.id}'),
                    tooltip: 'Edit type',
                    iconSize: 16,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => showTypeEditor(context, c, type: t),
                  )),
            _item(context, 'New type', Icons.add, false,
                () => showTypeEditor(context, c),
                key: const Key('new-type')),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text('PROJECTS',
                  style: Theme.of(context).textTheme.labelSmall),
            ),
            if (c.projects.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text('None yet', style: TextStyle(color: Colors.black54)),
              ),
            for (final p in c.projects)
              _item(context, p.name, Icons.folder_outlined,
                  c.project == p.name && !c.isSearching,
                  () => c.showProject(p.name)),
          ]),
        ),
        const Divider(height: 1),
        _item(context, 'Back up', Icons.backup_outlined, false,
            () => showBackupDialog(context, session),
            key: const Key('backup')),
        _item(context, 'Lock', Icons.lock_outline, false, session.lock,
            key: const Key('lock')),
        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _item(BuildContext context, String label, IconData icon,
      bool selected, VoidCallback onTap, {Key? key, Widget? trailing}) {
    final blue = Theme.of(context).colorScheme.primary;
    return InkWell(
      key: key,
      onTap: onTap,
      child: Container(
        color: selected ? blue.withValues(alpha: 0.12) : null,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(children: [
          Icon(icon, size: 20, color: selected ? blue : Colors.black54),
          const SizedBox(width: 12),
          Expanded(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: selected ? blue : null,
                    fontWeight: selected ? FontWeight.w600 : null)),
          ),
          ?trailing,
        ]),
      ),
    );
  }
}

class _ResultsPane extends StatelessWidget {
  const _ResultsPane({
    required this.c,
    required this.searchFocus,
    required this.searchText,
    required this.onChanged,
    required this.onSelect,
    required this.onNew,
  });
  final BrowserController c;
  final FocusNode searchFocus;
  final TextEditingController searchText;
  final ValueChanged<String> onChanged;
  final ValueChanged<int> onSelect;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const Key('search'),
              controller: searchText,
              focusNode: searchFocus,
              onChanged: onChanged,
              decoration: InputDecoration(
                hintText: 'Search (${shortcutLabel('K')})',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filled(
            key: const Key('new'),
            tooltip: 'New entry (${shortcutLabel('N')})',
            icon: const Icon(Icons.add),
            onPressed: onNew,
          ),
        ]),
      ),
      Expanded(
        child: c.results.isEmpty
            ? Center(
                child: Text(
                  c.isSearching ? 'No results for "${c.query}"' : 'No entries yet',
                  style: TextStyle(color: grey),
                ),
              )
            : ListView.builder(
                itemCount: c.results.length,
                itemBuilder: (context, i) {
                  final r = c.results[i];
                  final selected = c.selected?.id == r.id;
                  final blue = Theme.of(context).colorScheme.primary;
                  return InkWell(
                    key: Key('result-${r.id}'),
                    onTap: () => onSelect(r.id),
                    child: Container(
                      color: selected ? blue.withValues(alpha: 0.10) : null,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Row(children: [
                        Icon(typeIcon(r.type, c.customTypeOf(r.customTypeId)),
                            size: 20, color: grey),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.title, overflow: TextOverflow.ellipsis),
                                Text(
                                  [
                                    typeLabel(r.type, c.customTypeOf(r.customTypeId)),
                                    if (r.projectName != null) r.projectName!,
                                  ].join(' · '),
                                  style: TextStyle(color: grey, fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ]),
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    ]);
  }
}
