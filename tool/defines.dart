import 'dart:convert';
import 'dart:io';

/// Writes dart_defines.json with the two values the app may contain.
/// Nothing else from .env is ever passed to the Flutter build.
void main() {
  const allowed = ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY'];
  final values = <String, String>{};
  for (final line in File('.env').readAsLinesSync()) {
    final at = line.indexOf('=');
    if (at < 0) continue;
    final name = line.substring(0, at).trim();
    if (allowed.contains(name)) values[name] = line.substring(at + 1).trim().replaceAll(RegExp('^["\']|["\']\$'), '');
  }
  final missing = allowed.where((n) => (values[n] ?? '').isEmpty);
  if (missing.isNotEmpty) {
    stderr.writeln('Missing in .env: ${missing.join(', ')}');
    exit(1);
  }
  File('dart_defines.json').writeAsStringSync(jsonEncode(values));
  stdout.writeln('Wrote dart_defines.json');
}
