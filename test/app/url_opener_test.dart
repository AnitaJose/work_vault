import 'package:flutter_test/flutter_test.dart';
import 'package:work_vault/app/url_opener.dart';

void main() {
  group('safeWebUri accepts web addresses', () {
    const cases = {
      'https://wiki.demo.example/home': 'https://wiki.demo.example/home',
      'http://192.0.2.10:8080/x?a=1': 'http://192.0.2.10:8080/x?a=1',
      '  https://demo.example  ': 'https://demo.example',
      'demo.example/path': 'https://demo.example/path',
      '192.0.2.10': 'https://192.0.2.10',
      'localhost:3000/app': 'https://localhost:3000/app',
      '192.0.2.10:8443': 'https://192.0.2.10:8443',
    };
    cases.forEach((input, expected) {
      test(input, () => expect(safeWebUri(input).toString(), expected));
    });
  });

  group('safeWebUri rejects everything else', () {
    for (final input in [
      '',
      '   ',
      'javascript:alert(1)',
      'JavaScript:alert(1)',
      'file:///etc/passwd',
      'mailto:someone@example.invalid',
      'ftp://demo.example/file',
      'data:text/html,hi',
      'ssh://192.0.2.10',
      'https://',
      'http:///nohost',
    ]) {
      test('"$input"', () => expect(safeWebUri(input), isNull));
    }
  });
}
