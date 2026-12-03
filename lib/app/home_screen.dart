// The unlocked window: sidebar | results | detail.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../data/vault_repository.dart';
import 'browser_controller.dart';
import 'demo_data.dart';
import 'entry_detail.dart';
import 'labels.dart';
import 'theme.dart';
import 'vault_session.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.session, this.seedDemo = false});
  final VaultSession session;
  final bool seedDemo;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final BrowserController _c;
  final _searchFocus = FocusNode();
  final _searchText = TextEditingController();
  Timer? _debounce;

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

  void _newEntry() {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
          content: Text('The add form arrives in Milestone 5.')));
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): _focusSearch,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newEntry,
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
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: _c.selected == null
                    ? const Center(child: Text('Select an entry'))
                    : EntryDetail(
                        key: ValueKey(_c.selected!.id),
                        entry: _c.selected!,
                        controller: _c,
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
            for (final t in EntryType.values)
              _item(context, typeLabelPlural(t), typeIcon(t),
                  c.type == t && !c.isSearching, () => c.showType(t)),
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
        _item(context, 'Back up', Icons.backup_outlined, false, () {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(const SnackBar(
                content: Text('Backup arrives in Milestone 6.')));
        }),
        _item(context, 'Lock', Icons.lock_outline, false, session.lock,
            key: const Key('lock')),
        const SizedBox(height: 8),
      ]),
    );
  }

  Widget _item(BuildContext context, String label, IconData icon,
      bool selected, VoidCallback onTap, {Key? key}) {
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
  });
  final BrowserController c;
  final FocusNode searchFocus;
  final TextEditingController searchText;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final grey = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          key: const Key('search'),
          controller: searchText,
          focusNode: searchFocus,
          onChanged: onChanged,
          decoration: const InputDecoration(
            hintText: 'Search (Ctrl+K)',
            prefixIcon: Icon(Icons.search),
            isDense: true,
          ),
        ),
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
                    onTap: () => c.select(r.id),
                    child: Container(
                      color: selected ? blue.withValues(alpha: 0.10) : null,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      child: Row(children: [
                        Icon(typeIcon(r.type), size: 20, color: grey),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.title, overflow: TextOverflow.ellipsis),
                                Text(
                                  [
                                    typeLabel(r.type),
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
