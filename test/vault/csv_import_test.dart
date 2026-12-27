import 'package:flutter_test/flutter_test.dart';
import 'package:lock/security/crypto_service.dart';
import 'package:lock/security/record_crypto.dart';
import 'package:lock/vault/csv_import.dart';
import 'package:lock/vault/in_memory_store.dart';
import 'package:lock/vault/vault_service.dart';

void main() {
  test('parses quotes, commas, escaped quotes, line breaks, CRLF and BOM', () {
    final t = parseCsv(
      '\uFEFFa,b,c\r\n"x,1","he said ""hi""","line1\nline2"\r\n',
    );
    expect(t, [
      ['a', 'b', 'c'],
      ['x,1', 'he said "hi"', 'line1\nline2'],
    ]);
  });

  test('last row without a trailing newline and blank lines are handled', () {
    expect(parseCsv('a,b\n\n1,2'), [
      ['a', 'b'],
      ['1', '2'],
    ]);
  });

  test('Chrome-style export', () {
    final p = parseImport(
      'name,url,username,password,note\n'
      'GitHub,https://github.com/login,alex,"p,w""1",work\n'
      ',https://www.netflix.com/login,al,pw2,\n',
    );
    expect(p.skipped, 0);
    expect(p.rows.length, 2);
    expect(p.rows[0].name, 'GitHub');
    expect(p.rows[0].password, 'p,w"1');
    expect(p.rows[0].notes, 'work');
    expect(p.rows[1].name, 'netflix.com'); // name taken from the URL
  });

  test('other column names (Bitwarden, 1Password style)', () {
    final p = parseImport(
      'Title,Login_URI,Login_Username,Login_Password,Notes\nBank,bank.example,bob,s3cret,hello\n',
    );
    expect(p.rows.single.name, 'Bank');
    expect(p.rows.single.username, 'bob');
    expect(p.rows.single.password, 's3cret');
  });

  test('rows without a password or a name are skipped and counted', () {
    final p = parseImport('name,username,password\nA,u,\n,u,pw\nB,u,pw\n');
    expect(p.rows.map((r) => r.name), ['B']);
    expect(p.skipped, 2);
  });

  test('missing password column is an error; empty input is empty', () {
    expect(
      () => parseImport('name,username\nA,u\n'),
      throwsA(isA<FormatException>()),
    );
    expect(parseImport('').rows, isEmpty);
  });

  test(
    'importInto saves everything, skips duplicates, passwords readable',
    () async {
      final crypto = CryptoService();
      final svc = VaultService(
        store: InMemoryVaultStore(),
        crypto: RecordCrypto(crypto),
      );
      await svc.unlock(await crypto.generateKey());
      await svc.create(name: 'GitHub', username: 'Alex', password: 'existing');

      final rows = parseImport(
        'name,username,password\n'
        'github,alex,dup-ignored\nSpotify,al,Str0ng!Pass#Word1\nSpotify,al,again\n',
      ).rows;
      final s = await importInto(svc, rows);
      expect(s.imported, 1);
      expect(s.duplicates, 2);
      expect(svc.list().length, 2);
      final spotify = svc.list(query: 'spotify').single;
      expect((await svc.reveal(spotify.id)).password, 'Str0ng!Pass#Word1');
      final gh = svc.list(query: 'github').single;
      expect((await svc.reveal(gh.id)).password, 'existing'); // untouched
    },
  );
}
