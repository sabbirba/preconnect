import 'dart:typed_data';

class JpegPixels {
  const JpegPixels(this.width, this.height, this.rgba, this.quality);

  final int width;
  final int height;
  final Uint8List rgba;
  final int quality;
}

Uint8List encodeJpegPixels(JpegPixels pixels) => _JpegWriter(
  pixels.quality.clamp(1, 100),
).encode(pixels.width, pixels.height, pixels.rgba);

const List<int> _zigzag = [
  0, 1, 5, 6, 14, 15, 27, 28, 2, 4, 7, 13, 16, 26, 29, 42, //
  3, 8, 12, 17, 25, 30, 41, 43, 9, 11, 18, 24, 31, 40, 44, 53,
  10, 19, 23, 32, 39, 45, 52, 54, 20, 22, 33, 38, 46, 51, 55, 60,
  21, 34, 37, 47, 50, 56, 59, 61, 35, 36, 48, 49, 57, 58, 62, 63,
];

const List<int> _lumaQuant = [
  16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, //
  14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62,
  18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92,
  49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99,
];

const List<int> _chromaQuant = [
  17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, //
  24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99, 99, 99, 99,
  99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
  99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99,
];

const List<double> _aanScale = [
  1.0,
  1.387039845,
  1.306562965,
  1.175875602,
  1.0,
  0.785694958,
  0.541196100,
  0.275899379,
];

const List<int> _dcValues = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
const List<int> _dcLumaCounts = [
  0,
  1,
  5,
  1,
  1,
  1,
  1,
  1,
  1,
  0,
  0,
  0,
  0,
  0,
  0,
  0,
];
const List<int> _dcChromaCounts = [
  0,
  3,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  1,
  0,
  0,
  0,
  0,
  0,
];
const List<int> _acLumaCounts = [
  0,
  2,
  1,
  3,
  3,
  2,
  4,
  3,
  5,
  5,
  4,
  4,
  0,
  0,
  1,
  0x7d,
];
const List<int> _acChromaCounts = [
  0,
  2,
  1,
  2,
  4,
  4,
  3,
  4,
  7,
  5,
  4,
  4,
  0,
  1,
  2,
  0x77,
];

const List<int> _acLumaValues = [
  0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, //
  0x13, 0x51, 0x61, 0x07, 0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08,
  0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0, 0x24, 0x33, 0x62, 0x72,
  0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28,
  0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45,
  0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59,
  0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74, 0x75,
  0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
  0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3,
  0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6,
  0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9,
  0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
  0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4,
  0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa,
];

const List<int> _acChromaValues = [
  0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, //
  0x51, 0x07, 0x61, 0x71, 0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91,
  0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0, 0x15, 0x62, 0x72, 0xd1,
  0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26,
  0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44,
  0x45, 0x46, 0x47, 0x48, 0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58,
  0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69, 0x6a, 0x73, 0x74,
  0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
  0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a,
  0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4,
  0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7,
  0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
  0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4,
  0xf5, 0xf6, 0xf7, 0xf8, 0xf9, 0xfa,
];

class _Huffman {
  _Huffman(this.counts, this.values) {
    var next = 0;
    var index = 0;
    for (var length = 1; length <= 16; length++) {
      for (var i = 0; i < counts[length - 1]; i++) {
        final value = values[index++];
        code[value] = next++;
        size[value] = length;
      }
      next <<= 1;
    }
  }

  final List<int> counts;
  final List<int> values;
  final Int32List code = Int32List(256);
  final Uint8List size = Uint8List(256);
}

final _Huffman _dcLuma = _Huffman(_dcLumaCounts, _dcValues);
final _Huffman _dcChroma = _Huffman(_dcChromaCounts, _dcValues);
final _Huffman _acLuma = _Huffman(_acLumaCounts, _acLumaValues);
final _Huffman _acChroma = _Huffman(_acChromaCounts, _acChromaValues);

class _JpegWriter {
  _JpegWriter(int quality) {
    final scale = quality < 50 ? 5000 ~/ quality : 200 - quality * 2;
    for (var i = 0; i < 64; i++) {
      _luma[_zigzag[i]] = ((_lumaQuant[i] * scale + 50) ~/ 100).clamp(1, 255);
      _chroma[_zigzag[i]] = ((_chromaQuant[i] * scale + 50) ~/ 100).clamp(
        1,
        255,
      );
    }
    for (var row = 0; row < 8; row++) {
      for (var col = 0; col < 8; col++) {
        final k = row * 8 + col;
        final factor = _aanScale[row] * _aanScale[col] * 8;
        _lumaDivisor[k] = 1 / (_luma[_zigzag[k]] * factor);
        _chromaDivisor[k] = 1 / (_chroma[_zigzag[k]] * factor);
      }
    }
  }

  final Uint8List _luma = Uint8List(64);
  final Uint8List _chroma = Uint8List(64);
  final Float64List _lumaDivisor = Float64List(64);
  final Float64List _chromaDivisor = Float64List(64);
  final Int32List _block = Int32List(64);
  Uint8List _out = Uint8List(1 << 16);
  int _length = 0;
  int _bits = 0;
  int _bitCount = 0;

  Uint8List encode(int width, int height, Uint8List rgba) {
    _writeHeaders(width, height);
    final y = Float64List(64);
    final u = Float64List(64);
    final v = Float64List(64);
    var dcY = 0;
    var dcU = 0;
    var dcV = 0;
    for (var top = 0; top < height; top += 8) {
      for (var left = 0; left < width; left += 8) {
        for (var i = 0; i < 64; i++) {
          final row = top + (i >> 3);
          final col = left + (i & 7);
          final p =
              ((row < height ? row : height - 1) * width +
                  (col < width ? col : width - 1)) *
              4;
          final r = rgba[p].toDouble();
          final g = rgba[p + 1].toDouble();
          final b = rgba[p + 2].toDouble();
          y[i] = 0.299 * r + 0.587 * g + 0.114 * b - 128;
          u[i] = -0.16874 * r - 0.33126 * g + 0.5 * b;
          v[i] = 0.5 * r - 0.41869 * g - 0.08131 * b;
        }
        dcY = _encodeBlock(y, _lumaDivisor, dcY, _dcLuma, _acLuma);
        dcU = _encodeBlock(u, _chromaDivisor, dcU, _dcChroma, _acChroma);
        dcV = _encodeBlock(v, _chromaDivisor, dcV, _dcChroma, _acChroma);
      }
    }
    if (_bitCount > 0) {
      final pad = 8 - _bitCount;
      _writeBits((1 << pad) - 1, pad);
    }
    _word(0xFFD9);
    return Uint8List.sublistView(_out, 0, _length);
  }

  void _writeHeaders(int width, int height) {
    _word(0xFFD8);
    _word(0xFFE0);
    _word(16);
    _bytes(const [0x4A, 0x46, 0x49, 0x46, 0, 1, 1, 0]);
    _word(1);
    _word(1);
    _bytes(const [0, 0]);
    _word(0xFFDB);
    _word(132);
    _byte(0);
    _bytes(_luma);
    _byte(1);
    _bytes(_chroma);
    _word(0xFFC0);
    _word(17);
    _byte(8);
    _word(height);
    _word(width);
    _bytes(const [3, 1, 0x11, 0, 2, 0x11, 1, 3, 0x11, 1]);
    _word(0xFFC4);
    _word(418);
    for (final (id, table) in [
      (0x00, _dcLuma),
      (0x10, _acLuma),
      (0x01, _dcChroma),
      (0x11, _acChroma),
    ]) {
      _byte(id);
      _bytes(table.counts);
      _bytes(table.values);
    }
    _word(0xFFDA);
    _word(12);
    _bytes(const [3, 1, 0, 2, 0x11, 3, 0x11, 0, 0x3F, 0]);
  }

  int _encodeBlock(
    Float64List data,
    Float64List divisor,
    int previousDc,
    _Huffman dcTable,
    _Huffman acTable,
  ) {
    _forwardDct(data);
    for (var i = 0; i < 64; i++) {
      final value = data[i] * divisor[i];
      _block[_zigzag[i]] = value > 0
          ? (value + 0.5).toInt()
          : (value - 0.5).toInt();
    }
    final dc = _block[0].clamp(-1023, 1023);
    final diff = dc - previousDc;
    final dcCategory = _category(diff);
    _writeBits(dcTable.code[dcCategory], dcTable.size[dcCategory]);
    _writeBits(_magnitude(diff, dcCategory), dcCategory);
    var last = 63;
    while (last > 0 && _block[last] == 0) {
      last--;
    }
    var i = 1;
    while (i <= last) {
      final start = i;
      while (_block[i] == 0) {
        i++;
      }
      var zeros = i - start;
      while (zeros >= 16) {
        _writeBits(acTable.code[0xF0], acTable.size[0xF0]);
        zeros -= 16;
      }
      final value = _block[i].clamp(-1023, 1023);
      final category = _category(value);
      final symbol = (zeros << 4) | category;
      _writeBits(acTable.code[symbol], acTable.size[symbol]);
      _writeBits(_magnitude(value, category), category);
      i++;
    }
    if (last != 63) _writeBits(acTable.code[0], acTable.size[0]);
    return dc;
  }

  static int _category(int value) {
    var magnitude = value < 0 ? -value : value;
    var bits = 0;
    while (magnitude > 0) {
      bits++;
      magnitude >>= 1;
    }
    return bits;
  }

  static int _magnitude(int value, int category) =>
      value < 0 ? value + (1 << category) - 1 : value;

  static void _forwardDct(Float64List d) {
    for (var o = 0; o < 64; o += 8) {
      _dct8(d, o, 1);
    }
    for (var o = 0; o < 8; o++) {
      _dct8(d, o, 8);
    }
  }

  static void _dct8(Float64List d, int o, int s) {
    final t0 = d[o] + d[o + 7 * s];
    final t7 = d[o] - d[o + 7 * s];
    final t1 = d[o + s] + d[o + 6 * s];
    final t6 = d[o + s] - d[o + 6 * s];
    final t2 = d[o + 2 * s] + d[o + 5 * s];
    final t5 = d[o + 2 * s] - d[o + 5 * s];
    final t3 = d[o + 3 * s] + d[o + 4 * s];
    final t4 = d[o + 3 * s] - d[o + 4 * s];
    final e10 = t0 + t3;
    final e13 = t0 - t3;
    final e11 = t1 + t2;
    final e12 = t1 - t2;
    d[o] = e10 + e11;
    d[o + 4 * s] = e10 - e11;
    final z1 = (e12 + e13) * 0.707106781;
    d[o + 2 * s] = e13 + z1;
    d[o + 6 * s] = e13 - z1;
    final o10 = t4 + t5;
    final o11 = t5 + t6;
    final o12 = t6 + t7;
    final z5 = (o10 - o12) * 0.382683433;
    final z2 = 0.541196100 * o10 + z5;
    final z4 = 1.306562965 * o12 + z5;
    final z3 = o11 * 0.707106781;
    final z11 = t7 + z3;
    final z13 = t7 - z3;
    d[o + 5 * s] = z13 + z2;
    d[o + 3 * s] = z13 - z2;
    d[o + s] = z11 + z4;
    d[o + 7 * s] = z11 - z4;
  }

  void _writeBits(int value, int length) {
    if (length == 0) return;
    _bits = (_bits << length) | (value & ((1 << length) - 1));
    _bitCount += length;
    while (_bitCount >= 8) {
      _bitCount -= 8;
      final byte = (_bits >> _bitCount) & 0xFF;
      _byte(byte);
      if (byte == 0xFF) _byte(0);
    }
    _bits &= (1 << _bitCount) - 1;
  }

  void _byte(int value) {
    if (_length == _out.length) {
      _out = Uint8List(_out.length * 2)..setRange(0, _length, _out);
    }
    _out[_length++] = value;
  }

  void _word(int value) {
    _byte((value >> 8) & 0xFF);
    _byte(value & 0xFF);
  }

  void _bytes(List<int> values) {
    for (final value in values) {
      _byte(value);
    }
  }
}
