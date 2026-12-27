import 'vault_service.dart';

class ImportRow {
  final String name;
  final String username;
  final String password;
  final String notes;
  const ImportRow({
    required this.name,
    required this.username,
    required this.password,
    this.notes = '',
  });
}

class ImportParse {
  final List<ImportRow> rows;
  final int skipped; // rows without a usable name or password
  const ImportParse(this.rows, this.skipped);
}

class ImportSummary {
  final int imported;
  final int duplicates;
  const ImportSummary(this.imported, this.duplicates);
}

/// RFC 4180 style CSV parser: quoted fields, escaped quotes, commas and line
/// breaks inside quotes, CRLF, and a leading byte-order mark.
List<List<String>> parseCsv(String input) {
  var text = input;
  if (text.startsWith('\uFEFF')) text = text.substring(1);
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var inQuotes = false;
  var touched = false;

  void endRow() {
    row.add(field.toString());
    field.clear();
    if (row.any((f) => f.trim().isNotEmpty)) rows.add(row);
    row = <String>[];
    touched = false;
  }

  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
      } else {
        field.write(c);
      }
      i++;
      continue;
    }
    if (c == '"') {
      inQuotes = true;
      touched = true;
    } else if (c == ',') {
      row.add(field.toString());
      field.clear();
      touched = true;
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      field.write(c);
      touched = true;
    }
    i++;
  }
  if (touched || field.isNotEmpty || row.isNotEmpty) endRow();
  return rows;
}

const _nameKeys = {'name', 'title', 'site', 'website', 'account', 'service'};
const _urlKeys = {'url', 'login_uri', 'login uri', 'origin', 'web site'};
const _userKeys = {
  'username',
  'login_username',
  'user name',
  'user',
  'login',
  'email',
  'e-mail',
};
const _passKeys = {'password', 'login_password', 'pass'};
const _noteKeys = {'note', 'notes', 'extra', 'comment', 'comments'};

int _col(List<String> header, Set<String> keys) =>
    header.indexWhere((h) => keys.contains(h.trim().toLowerCase()));

String _hostOf(String url) {
  final u = Uri.tryParse(url.contains('://') ? url : 'https://$url');
  final h = u?.host ?? '';
  return h.startsWith('www.') ? h.substring(4) : h;
}

/// Understands exports from Chrome, Edge, Firefox, Bitwarden, 1Password and
/// most other managers (they all use name/url/username/password columns).
/// Throws [FormatException] if there is no password column.
ImportParse parseImport(String csv) {
  final table = parseCsv(csv);
  if (table.isEmpty) return const ImportParse([], 0);
  final header = table.first;
  final pass = _col(header, _passKeys);
  if (pass < 0) {
    throw const FormatException(
      'No "password" column found. The first line must contain column names.',
    );
  }
  final name = _col(header, _nameKeys);
  final url = _col(header, _urlKeys);
  final user = _col(header, _userKeys);
  final note = _col(header, _noteKeys);

  String cell(List<String> r, int i) =>
      i >= 0 && i < r.length ? r[i].trim() : '';

  final rows = <ImportRow>[];
  var skipped = 0;
  for (final r in table.skip(1)) {
    final password = i0(r, pass);
    var n = cell(r, name);
    if (n.isEmpty) n = _hostOf(cell(r, url));
    if (n.isEmpty) n = cell(r, url);
    if (n.isEmpty || password.isEmpty) {
      skipped++;
      continue;
    }
    rows.add(
      ImportRow(
        name: n,
        username: cell(r, user),
        password: password, // kept exactly as exported (no trimming)
        notes: cell(r, note),
      ),
    );
  }
  return ImportParse(rows, skipped);
}

String i0(List<String> r, int i) => i >= 0 && i < r.length ? r[i] : '';

/// Saves rows into the vault, skipping accounts that already exist
/// (same name and username, ignoring case).
Future<ImportSummary> importInto(
  VaultService service,
  List<ImportRow> rows,
) async {
  final seen = <String>{
    for (final e in service.list())
      '${e.name.toLowerCase()}|${e.username.toLowerCase()}',
  };
  var imported = 0, dup = 0;
  for (final r in rows) {
    final key =
        '${r.name.trim().toLowerCase()}|${r.username.trim().toLowerCase()}';
    if (!seen.add(key)) {
      dup++;
      continue;
    }
    await service.create(
      name: r.name,
      username: r.username,
      password: r.password,
      notes: r.notes,
    );
    imported++;
  }
  return ImportSummary(imported, dup);
}
