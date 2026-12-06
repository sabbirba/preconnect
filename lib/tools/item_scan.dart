import 'package:flutter/services.dart';

class ItemScan {
  const ItemScan({this.category, this.cardId = ''});

  static const ItemScan empty = ItemScan();

  final String? category;
  final String cardId;
}

const MethodChannel _channel = MethodChannel('preconnect/item_scan');

const Map<String, List<String>> _categoryWords = <String, List<String>>{
  'ID Card': <String>['id card', 'identity card', 'badge', 'card'],
  'Phone': <String>['phone', 'smartphone', 'iphone', 'mobile', 'cellular'],
  'Wallet': <String>['wallet', 'purse'],
  'Keys': <String>['key', 'keychain', 'keyring'],
  'Earbuds': <String>['earbud', 'headphone', 'earphone', 'airpod', 'headset'],
  'Charger': <String>['charger', 'cable', 'adapter', 'power bank'],
  'Bottle': <String>['bottle', 'flask', 'tumbler'],
  'Umbrella': <String>['umbrella'],
  'Bag': <String>['bag', 'backpack', 'handbag', 'luggage', 'satchel'],
  'Book': <String>['book', 'notebook', 'paper', 'publication'],
  'Calculator': <String>['calculator'],
  'Laptop': <String>['laptop', 'computer', 'macbook', 'netbook'],
  'Glasses': <String>['glasses', 'sunglasses', 'eyewear', 'spectacles'],
};

String? categoryForLabels(List<String> labels) {
  for (final label in labels) {
    final lower = label.toLowerCase();
    for (final entry in _categoryWords.entries) {
      if (entry.value.any(
        (word) => RegExp('\\b${RegExp.escape(word)}').hasMatch(lower),
      )) {
        return entry.key;
      }
    }
  }
  return null;
}

String cardIdFrom(String text) =>
    RegExp(r'(?<!\d)(\d{8})(?!\d)').firstMatch(text)?.group(1) ?? '';

ItemScan itemScanFrom(List<String> labels, String text) {
  final cardId = cardIdFrom(text);
  final looksLikeCard =
      cardId.isNotEmpty &&
      RegExp(r'BRAC|UNIVERSITY|STUDENT', caseSensitive: false).hasMatch(text);
  final category = looksLikeCard ? 'ID Card' : categoryForLabels(labels);
  return ItemScan(
    category: category,
    cardId: category == 'ID Card' ? cardId : '',
  );
}

Future<ItemScan> scanItemPhoto(Uint8List bytes) async {
  try {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'scan',
      <String, Object?>{'bytes': bytes},
    );
    if (result == null) return ItemScan.empty;
    final labels = result['labels'];
    return itemScanFrom(
      labels is List ? labels.map((e) => '$e').toList() : const <String>[],
      '${result['text'] ?? ''}',
    );
  } on MissingPluginException {
    return ItemScan.empty;
  } on PlatformException {
    return ItemScan.empty;
  }
}
