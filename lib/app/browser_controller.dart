// What the three panes show: the filter, the search text and the selection.
import 'package:flutter/foundation.dart';

import '../data/models.dart';
import '../data/vault_repository.dart';

class BrowserController extends ChangeNotifier {
  BrowserController(this.repo) {
    _reload();
  }

  final VaultRepository repo;

  EntryType? type;
  String? project;
  String query = '';
  List<EntrySummary> results = const [];
  List<Project> projects = const [];
  Entry? selected;

  bool get isSearching => query.isNotEmpty;
  bool get isAll => type == null && project == null && !isSearching;

  void showAll() {
    type = null;
    project = null;
    query = '';
    _reload();
  }

  void showType(EntryType t) {
    type = t;
    project = null;
    query = '';
    _reload();
  }

  void showProject(String name) {
    type = null;
    project = name;
    query = '';
    _reload();
  }

  /// Searching looks at every entry, so it replaces any sidebar filter.
  void setQuery(String text) {
    final q = text.trim();
    if (q == query) return;
    query = q;
    if (q.isNotEmpty) {
      type = null;
      project = null;
    }
    _reload();
  }

  void select(int? id) {
    selected = id == null ? null : repo.getEntry(id);
    notifyListeners();
  }

  /// Jump to an entry from anywhere (e.g. a linked server).
  void openEntry(int id) {
    type = null;
    project = null;
    query = '';
    selected = repo.getEntry(id);
    _reload();
  }

  /// Saves (insert or update) and shows the result: the entry is selected,
  /// and if the current filter would hide it the view returns to All.
  /// Returns the entry id.
  int save(Entry e) {
    final id = repo.saveEntry(e);
    selected = repo.getEntry(id);
    _reload();
    if (!results.any((r) => r.id == id)) {
      type = null;
      project = null;
      query = '';
      _reload();
    }
    return id;
  }

  void deleteEntry(int id) {
    repo.deleteEntry(id);
    if (selected?.id == id) selected = null;
    _reload();
  }

  String? titleOf(int id) => repo.getEntry(id)?.title;

  /// Re-reads everything (call after the data changed).
  void refresh() => _reload();

  void _reload() {
    projects = repo.listProjects();
    // The project being viewed may have just disappeared (its last entry
    // was moved or deleted).
    if (project != null && !projects.any((p) => p.name == project)) {
      project = null;
    }
    results = isSearching
        ? repo.search(query)
        : repo.listEntries(type: type, projectName: project);
    final s = selected;
    if (s != null) selected = repo.getEntry(s.id!);
    notifyListeners();
  }
}
