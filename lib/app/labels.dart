import 'package:material_ui/material_ui.dart';

import '../data/models.dart';

String typeLabel(EntryType t) => switch (t) {
      EntryType.server => 'Server',
      EntryType.service => 'Service',
      EntryType.errorFix => 'Error fix',
      EntryType.command => 'Command',
      EntryType.link => 'Link',
      EntryType.note => 'Note',
    };

String typeLabelPlural(EntryType t) => switch (t) {
      EntryType.server => 'Servers',
      EntryType.service => 'Services',
      EntryType.errorFix => 'Error fixes',
      EntryType.command => 'Commands',
      EntryType.link => 'Links',
      EntryType.note => 'Notes',
    };

IconData typeIcon(EntryType t) => switch (t) {
      EntryType.server => Icons.dns_outlined,
      EntryType.service => Icons.public,
      EntryType.errorFix => Icons.build_outlined,
      EntryType.command => Icons.terminal,
      EntryType.link => Icons.link,
      EntryType.note => Icons.sticky_note_2_outlined,
    };
