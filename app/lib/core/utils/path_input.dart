/// Turns pasted text into a list of paths.
///
/// Explorer and many chat apps copy paths as `"C:\A b\file.txt"` and may put
/// several quoted paths on one line. Unquoted input is treated as one path per
/// line, so a folder name that contains spaces still works.
List<String> parsePastedPaths(String raw) {
  final paths = <String>[];
  void add(String value) {
    final path = value.trim();
    if (path.isEmpty) return;
    if (!paths.contains(path)) paths.add(path);
  }

  for (final line in raw.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final quoted = RegExp(r'"([^"]+)"').allMatches(trimmed);
    if (quoted.isNotEmpty) {
      for (final match in quoted) {
        add(match.group(1) ?? '');
      }
      continue;
    }
    var value = trimmed;
    if (value.length >= 2 &&
        ((value.startsWith("'") && value.endsWith("'")) ||
            (value.startsWith('"') && value.endsWith('"')))) {
      value = value.substring(1, value.length - 1);
    }
    add(value);
  }
  return paths;
}
