// Fake entries for trying the app. Only used when WORK_VAULT_DEMO=1 in a
// debug build, and only on an empty vault. Nothing here is real.
import '../data/models.dart';
import '../data/vault_repository.dart';

void seedDemoData(VaultRepository repo) {
  if (repo.listEntries().isNotEmpty) return;

  final web = repo.saveEntry(Entry(
    type: EntryType.server,
    title: 'Demo web server',
    projectName: 'Demo Project A',
    host: '192.0.2.10',
    url: 'https://web.demo.example/admin',
    body: 'Fake server used for trying the app.',
    tags: ['demo', 'linux'],
    logins: [
      Login(label: 'root', username: 'demo-root', secret: 'demo-fake-password-1',
          remark: 'Pretend this is rotated monthly'),
      Login(label: 'deploy', username: 'demo-deploy', secret: 'demo-fake-key-2'),
    ],
  ));
  repo.saveEntry(Entry(
    type: EntryType.server,
    title: 'Demo database server',
    projectName: 'Demo Project B',
    host: '192.0.2.20',
    body: 'Fake database host.',
    tags: ['demo', 'database'],
    logins: [Login(label: 'admin', username: 'demo-dba', secret: 'demo-fake-password-3')],
  ));
  repo.saveEntry(Entry(
    type: EntryType.service,
    title: 'Demo cloud dashboard',
    projectName: 'Demo Project A',
    url: 'https://dashboard.demo.example',
    body: 'Fake third-party service.',
    tags: ['demo'],
    logins: [Login(label: 'main', username: 'demo@example.invalid', secret: 'demo-fake-password-4')],
  ));
  repo.saveEntry(Entry(
    type: EntryType.service,
    title: 'Demo mail provider',
    url: 'https://mail.demo.example',
    logins: [Login(label: 'support', username: 'support@example.invalid', secret: 'demo-fake-password-5')],
  ));
  repo.saveEntry(Entry(
    type: EntryType.errorFix,
    title: 'Demo 502 Bad Gateway',
    projectName: 'Demo Project A',
    symptom: 'Site shows 502 after a deploy.',
    steps: '1. Check the service is running.\n2. Restart it.\n3. Look at the log.',
    tags: ['demo', 'nginx'],
    commands: [
      CommandItem(label: 'Status', command: 'systemctl status demo-app'),
      CommandItem(label: 'Restart', command: 'sudo systemctl restart demo-app'),
      CommandItem(label: 'Log', command: 'journalctl -u demo-app -n 50'),
    ],
    linkedEntryIds: [web],
  ));
  repo.saveEntry(Entry(
    type: EntryType.command,
    title: 'Demo disk usage',
    body: 'Shows which folders use the most space.',
    tags: ['demo'],
    commands: [CommandItem(command: 'du -sh * | sort -h')],
  ));
  repo.saveEntry(Entry(
    type: EntryType.command,
    title: 'Demo tail a log',
    body: 'Follows a log file live.',
    commands: [CommandItem(command: 'tail -f /var/log/demo.log')],
  ));
  repo.saveEntry(Entry(
    type: EntryType.link,
    title: 'Demo wiki',
    url: 'https://wiki.demo.example/home',
    body: 'Fake team wiki.',
    projectName: 'Demo Project B',
  ));
  repo.saveEntry(Entry(
    type: EntryType.note,
    title: 'Demo meeting notes',
    body: 'Remember to rotate the demo keys and update 192.0.2.10.',
    tags: ['demo'],
  ));
  repo.saveEntry(Entry(
    type: EntryType.note,
    title: 'Demo onboarding checklist',
    body: 'Fake checklist: get access, read the wiki, ask questions.',
  ));

  // A custom type, to show the sidebar and generic form.
  final wifiType = repo.saveCustomType(const CustomType(
    name: 'Demo Wi-Fi',
    icon: 'wifi',
    fields: [
      CustomField(label: 'Network', kind: FieldKind.text),
      CustomField(label: 'Password', kind: FieldKind.secret),
      CustomField(label: 'Portal', kind: FieldKind.url),
    ],
  ));
  final wifiFields = repo.getCustomType(wifiType)!.fields;
  repo.saveEntry(Entry(
    type: EntryType.custom,
    customTypeId: wifiType,
    title: 'Demo guest Wi-Fi',
    projectName: 'Demo Project B',
    body: 'Fake guest network for the demo.',
    tags: ['demo'],
    fieldValues: {
      wifiFields[0].id!: 'demo-guest-net',
      wifiFields[1].id!: 'demo-fake-wifi-pass',
      wifiFields[2].id!: 'https://portal.demo.example/login',
    },
  ));
}
