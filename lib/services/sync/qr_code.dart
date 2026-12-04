import 'dart:convert';
import 'dart:math' as math;

import 'pairing.dart';

/// Byte-mode QR Code, version 10 with level L error correction (ISO 18004).
/// Pairing and transfer frames use ASCII so the payload needs no ECI marker.
class LocalQrCode {
  LocalQrCode._(this.modules);

  static const size = 57;
  static const capacity = 271;
  static const _dataCodewords = 274;
  static const _eccLength = 18;

  final List<List<bool>> modules;

  static LocalQrCode encode(String payload) {
    final bytes = ascii.encode(payload);
    if (bytes.length > capacity) {
      throw const FormatException('QR payload exceeds capacity.');
    }
    final bits = <int>[];
    void append(int value, int width) {
      for (var shift = width - 1; shift >= 0; shift--) {
        bits.add((value >> shift) & 1);
      }
    }

    append(4, 4);
    append(bytes.length, 16);
    for (final byte in bytes) {
      append(byte, 8);
    }
    append(0, math.min(4, _dataCodewords * 8 - bits.length));
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final words = <int>[];
    for (var start = 0; start < bits.length; start += 8) {
      var word = 0;
      for (var offset = 0; offset < 8; offset++) {
        word = (word << 1) | bits[start + offset];
      }
      words.add(word);
    }
    for (var pad = 0; words.length < _dataCodewords; pad++) {
      words.add(pad.isEven ? 0xEC : 0x11);
    }
    final blocks = [
      words.sublist(0, 68),
      words.sublist(68, 136),
      words.sublist(136, 205),
      words.sublist(205),
    ];
    final generator = _generator();
    final parity = blocks.map((block) => _remainder(block, generator)).toList();
    final codewords = [
      for (var column = 0; column < 69; column++)
        for (final block in blocks)
          if (column < block.length) block[column],
      for (var column = 0; column < _eccLength; column++)
        for (final block in parity) block[column],
    ];

    final matrix = List.generate(size, (_) => List.filled(size, false));
    final reserved = List.generate(size, (_) => List.filled(size, false));
    void function(int x, int y, bool filled) {
      if (x < 0 || y < 0 || x >= size || y >= size) return;
      matrix[y][x] = filled;
      reserved[y][x] = true;
    }

    for (var index = 0; index < size; index++) {
      function(6, index, index.isEven);
      function(index, 6, index.isEven);
    }
    for (final (x, y) in const [(3, 3), (53, 3), (3, 53)]) {
      for (var dy = -4; dy <= 4; dy++) {
        for (var dx = -4; dx <= 4; dx++) {
          final distance = math.max(dx.abs(), dy.abs());
          function(x + dx, y + dy, distance != 2 && distance != 4);
        }
      }
    }
    for (final (x, y) in const [
      (6, 28),
      (28, 6),
      (28, 28),
      (28, 50),
      (50, 28),
      (50, 50),
    ]) {
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          function(x + dx, y + dy, math.max(dx.abs(), dy.abs()) != 1);
        }
      }
    }

    const levelAndMask = 1 << 3; // Level L, mask 0.
    var formatRemainder = levelAndMask;
    for (var index = 0; index < 10; index++) {
      formatRemainder =
          (formatRemainder << 1) ^ ((formatRemainder >> 9) * 0x537);
    }
    final format = ((levelAndMask << 10) | formatRemainder) ^ 0x5412;
    bool bit(int word, int index) => ((word >> index) & 1) != 0;
    for (var index = 0; index < 6; index++) {
      function(8, index, bit(format, index));
    }
    function(8, 7, bit(format, 6));
    function(8, 8, bit(format, 7));
    function(7, 8, bit(format, 8));
    for (var index = 9; index < 15; index++) {
      function(14 - index, 8, bit(format, index));
    }
    for (var index = 0; index < 8; index++) {
      function(size - 1 - index, 8, bit(format, index));
    }
    for (var index = 8; index < 15; index++) {
      function(8, size - 15 + index, bit(format, index));
    }
    function(8, size - 8, true);
    var versionRemainder = 10;
    for (var index = 0; index < 12; index++) {
      versionRemainder =
          (versionRemainder << 1) ^ ((versionRemainder >> 11) * 0x1F25);
    }
    final version = (10 << 12) | versionRemainder;
    for (var index = 0; index < 18; index++) {
      final a = size - 11 + index % 3;
      final b = index ~/ 3;
      function(a, b, bit(version, index));
      function(b, a, bit(version, index));
    }

    var index = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      final up = (right + 1) & 2 == 0;
      for (var row = 0; row < size; row++) {
        final y = up ? size - row - 1 : row;
        for (var offset = 0; offset < 2; offset++) {
          final x = right - offset;
          if (reserved[y][x]) continue;
          final value =
              index < codewords.length * 8 &&
              bit(codewords[index ~/ 8], 7 - index % 8);
          matrix[y][x] = value != (x + y).isEven;
          index++;
        }
      }
    }
    if (index != codewords.length * 8) {
      throw StateError('Inconsistent QR matrix dimensions.');
    }
    return LocalQrCode._(matrix);
  }

  static int _multiply(int a, int b) {
    var product = 0;
    for (var bit = 7; bit >= 0; bit--) {
      product = (product << 1) ^ ((product >> 7) * 0x11D);
      product ^= ((b >> bit) & 1) * a;
    }
    return product;
  }

  static List<int> _generator() {
    final result = List.filled(_eccLength, 0)..[_eccLength - 1] = 1;
    var root = 1;
    for (var term = 0; term < _eccLength; term++) {
      for (var index = 0; index < _eccLength; index++) {
        result[index] = _multiply(result[index], root);
        if (index + 1 < _eccLength) result[index] ^= result[index + 1];
      }
      root = _multiply(root, 2);
    }
    return result;
  }

  static List<int> _remainder(List<int> data, List<int> coefficients) {
    final result = List.filled(_eccLength, 0);
    for (final byte in data) {
      final factor = byte ^ result.first;
      for (var index = 0; index < _eccLength; index++) {
        final shifted = index + 1 < _eccLength ? result[index + 1] : 0;
        result[index] = shifted ^ _multiply(coefficients[index], factor);
      }
    }
    return result;
  }
}

class ShareQrFrames {
  static const _chunkLength = 230;
  static const _limit = 128;
  static const maxPayloadLength = _limit * _chunkLength;

  String? _transfer;
  int? _total;
  final _chunks = <int, String>{};

  int get count => _chunks.length;
  int? get total => _total;

  static List<String> split(String payload) {
    if (payload.isEmpty || payload.length > maxPayloadLength) {
      throw const FormatException(
        'This share is too large for QR. Use the encrypted file.',
      );
    }
    final id = randomToken(8);
    final count = (payload.length + _chunkLength - 1) ~/ _chunkLength;
    return [
      for (var index = 0; index < count; index++)
        'GTS1.$id.${index + 1}.$count.${payload.substring(index * _chunkLength, math.min(payload.length, (index + 1) * _chunkLength))}',
    ];
  }

  String? accept(String input) {
    final match = RegExp(
      r'^GTS1\.([A-Za-z0-9_-]{11})\.([1-9][0-9]{0,2})\.([1-9][0-9]{0,2})\.([A-Za-z0-9_-]{1,230})$',
    ).firstMatch(input.trim());
    if (match == null) {
      throw const FormatException('This is not a GhostThread share QR.');
    }
    final transfer = match[1]!;
    final index = int.parse(match[2]!);
    final total = int.parse(match[3]!);
    if (total > _limit ||
        index > total ||
        (_transfer != null && _transfer != transfer) ||
        (_total != null && _total != total)) {
      throw const FormatException('QR frames belong to different shares.');
    }
    final chunk = match[4]!;
    if (_chunks[index] case final previous? when previous != chunk) {
      throw const FormatException(
        'The QR frame conflicts with an earlier scan.',
      );
    }
    _transfer = transfer;
    _total = total;
    _chunks[index] = chunk;
    if (_chunks.length != total) return null;
    return [for (var index = 1; index <= total; index++) _chunks[index]!]
        .join();
  }
}
