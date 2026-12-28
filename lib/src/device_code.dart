import 'p256.dart';

/// Код телефона з відкритого ключа (SPKI DER): перші 55 біт SHA-256 →
/// 11 символів Crockford base32 + контрольний символ.
const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

String deviceCode(List<int> spkiDer) {
  final h = sha256(spkiDer);
  final bits = h
      .sublist(0, 7)
      .map((b) => b.toRadixString(2).padLeft(8, '0'))
      .join();
  final data = List.generate(
    11,
    (i) => _alphabet[int.parse(bits.substring(i * 5, i * 5 + 5), radix: 2)],
  ).join();
  return data + _checkChar(data);
}

String _checkChar(String data) {
  var sum = 0;
  for (var i = 0; i < data.length; i++) {
    sum += (i + 1) * _alphabet.indexOf(data[i]);
  }
  return _alphabet[sum % 32];
}

/// Кількість букв у прізвищі, імені, по батькові (по 5 біт — до 31).
/// Апостроф, дефіс не рахуються; по батькові немає — 0.
List<int> letterCounts(String fullName) {
  final words = fullName.trim().split(RegExp(r'\s+'));
  final letter = RegExp(r'\p{L}', unicode: true);
  return [
    for (var i = 0; i < 3; i++)
      i < words.length ? letter.allMatches(words[i]).length.clamp(0, 31) : 0,
  ];
}

/// Код з ПІБ (InTrack 1.143.0): 11 символів відбитка + 3 кількості букв +
/// контрольний = 15. Адміністратор звіряє кількості з маскою — і видає QR
/// саме тій особі, що ввела ПІБ на цьому телефоні.
String deviceCodeWithName(List<int> spkiDer, String fullName) {
  final data =
      deviceCode(spkiDer).substring(0, 11) +
      letterCounts(fullName).map((n) => _alphabet[n]).join();
  return data + _checkChar(data);
}

/// `XXXXX-XXXXX-XXXXX` (з ПІБ) чи `XXXX-XXXX-XXXX` — для показу людині.
String formatDeviceCode(String code) => code.length == 15
    ? '${code.substring(0, 5)}-${code.substring(5, 10)}-${code.substring(10)}'
    : '${code.substring(0, 4)}-${code.substring(4, 8)}-${code.substring(8)}';
