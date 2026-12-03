// Plain data classes. No database code here.

enum EntryType {
  server('server'),
  service('service'),
  errorFix('error_fix'),
  command('command'),
  link('link'),
  note('note');

  const EntryType(this.dbName);

  /// The text stored in the `type` column.
  final String dbName;

  static EntryType fromDb(String name) =>
      values.firstWhere((t) => t.dbName == name);
}

/// One login on a server or service. [secret] is a password or key.
class Login {
  Login({this.id, required this.label, this.username, this.secret, this.remark});
  final int? id;
  final String label;
  final String? username;
  final String? secret;
  final String? remark;
}

/// One command (error fixes and command entries).
class CommandItem {
  CommandItem({this.id, this.label, required this.command});
  final int? id;
  final String? label;
  final String command;
}

class Project {
  const Project(this.id, this.name);
  final int id;
  final String name;
}

/// A full entry. [id] is null until it has been saved.
class Entry {
  Entry({
    this.id,
    required this.type,
    required this.title,
    this.projectName,
    this.host,
    this.url,
    this.symptom,
    this.steps,
    this.body,
    this.tags = const [],
    this.logins = const [],
    this.commands = const [],
    this.linkedEntryIds = const [],
    this.createdAt,
    this.updatedAt,
  });

  final int? id;
  final EntryType type;
  final String title;
  final String? projectName;
  final String? host;
  final String? url;
  final String? symptom;
  final String? steps;

  /// Notes / description / "what a command does"; the UI labels it per type.
  final String? body;
  final List<String> tags;
  final List<Login> logins;
  final List<CommandItem> commands;

  /// Entries this one points to (e.g. an error fix -> its server).
  final List<int> linkedEntryIds;
  final DateTime? createdAt;
  final DateTime? updatedAt;
}

/// A light version of an entry for lists and search results.
class EntrySummary {
  const EntrySummary({
    required this.id,
    required this.type,
    required this.title,
    this.projectName,
  });
  final int id;
  final EntryType type;
  final String title;
  final String? projectName;
}
