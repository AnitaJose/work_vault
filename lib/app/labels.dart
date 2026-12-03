import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

/// The six fixed types, in sidebar order. Custom types are listed separately.
final builtInTypes = [
  for (final t in EntryType.values)
    if (t != EntryType.custom) t,
];

/// The fixed icon set offered for custom types, by the key stored in the vault.
const customIcons = <String, IconData>{
  'article': Icons.article_outlined,
  'wifi': Icons.wifi,
  'key': Icons.key,
  'credit_card': Icons.credit_card,
  'person': Icons.person_outline,
  'phone': Icons.phone_outlined,
  'email': Icons.mail_outline,
  'cloud': Icons.cloud_outlined,
  'storage': Icons.storage,
  'code': Icons.code,
  'bug': Icons.bug_report_outlined,
  'book': Icons.menu_book_outlined,
  'folder': Icons.folder_outlined,
  'star': Icons.star_outline,
  'shopping': Icons.shopping_cart_outlined,
  'home': Icons.home_outlined,
};

String fieldKindLabel(FieldKind k) => switch (k) {
      FieldKind.text => 'Single line',
      FieldKind.multiline => 'Multi-line',
      FieldKind.secret => 'Secret',
      FieldKind.url => 'URL',
    };

IconData customIcon(String key) => customIcons[key] ?? Icons.article_outlined;

/// For custom entries pass the [custom] type so its own name and icon show.
String typeLabel(EntryType t, [CustomType? custom]) => switch (t) {
      EntryType.server => 'Server',
      EntryType.service => 'Service',
      EntryType.errorFix => 'Error fix',
      EntryType.command => 'Command',
      EntryType.link => 'Link',
      EntryType.note => 'Note',
      EntryType.custom => custom?.name ?? 'Custom',
    };

String typeLabelPlural(EntryType t) => switch (t) {
      EntryType.server => 'Servers',
      EntryType.service => 'Services',
      EntryType.errorFix => 'Error fixes',
      EntryType.command => 'Commands',
      EntryType.link => 'Links',
      EntryType.note => 'Notes',
      EntryType.custom => 'Custom',
    };

IconData typeIcon(EntryType t, [CustomType? custom]) => switch (t) {
      EntryType.server => Icons.dns_outlined,
      EntryType.service => Icons.public,
      EntryType.errorFix => Icons.build_outlined,
      EntryType.command => Icons.terminal,
      EntryType.link => Icons.link,
      EntryType.note => Icons.sticky_note_2_outlined,
      EntryType.custom => customIcon(custom?.icon ?? ''),
    };
