import 'dart:math';

final Random _secureRandom = Random.secure();

/// Generates a random lower-case hex identifier.
String newId([String prefix = '']) {
  final bytes = List<int>.generate(12, (_) => _secureRandom.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return prefix.isEmpty ? hex : '${prefix}_$hex';
}

String newSecret([int byteLength = 24]) {
  final bytes = List<int>.generate(
    byteLength,
    (_) => _secureRandom.nextInt(256),
  );
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
