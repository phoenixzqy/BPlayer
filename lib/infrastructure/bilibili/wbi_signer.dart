import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../core/models.dart';
import 'bilibili_api.dart';

class WbiSigner {
  WbiSigner(this.api);
  final BilibiliApi api;
  String? _key;
  DateTime? _expires;
  Future<void>? _loading;
  Future<Map<String, String>> sign(Map<String, dynamic> parameters) async {
    if (_key == null || !_expires!.isAfter(DateTime.now())) {
      final pending = _loading ??= _loadKey();
      try {
        await pending;
      } finally {
        if (identical(_loading, pending)) _loading = null;
      }
    }
    return signWithKey(
      parameters,
      _key!,
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
  }

  Future<void> _loadKey() async {
    final nav = await api.get('/x/web-interface/nav', allowAnonymous: true);
    final images = nav['wbi_img'] as Map?;
    if (images == null) {
      throw const AppFailure.localized(MessageKey.signingUnavailable);
    }
    String key(dynamic value) =>
        Uri.parse(value as String).pathSegments.last.split('.').first;
    _key = mixin(key(images['img_url']), key(images['sub_url']));
    _expires = DateTime.now().add(const Duration(hours: 1));
  }

  static const _table = [
    46,
    47,
    18,
    2,
    53,
    8,
    23,
    32,
    15,
    50,
    10,
    31,
    58,
    3,
    45,
    35,
    27,
    43,
    5,
    49,
    33,
    9,
    42,
    19,
    29,
    28,
    14,
    39,
    12,
    38,
    41,
    13,
    37,
    48,
    7,
    16,
    24,
    55,
    40,
    61,
    26,
    17,
    0,
    1,
    60,
    51,
    30,
    4,
    22,
    25,
    54,
    21,
    56,
    59,
    6,
    63,
    57,
    62,
    11,
    36,
    20,
    34,
    44,
    52,
  ];
  static String mixin(String image, String sub) {
    final raw = image + sub;
    if (raw.length != 64) {
      throw const AppFailure.localized(MessageKey.signingChanged);
    }
    return _table.take(32).map((i) => raw[i]).join();
  }

  static Map<String, String> signWithKey(
    Map<String, dynamic> parameters,
    String key,
    int timestamp,
  ) {
    final values = {
      ...parameters,
      'wts': timestamp,
    }.map((k, v) => MapEntry(k, '$v'.replaceAll(RegExp("[!'()*]"), '')));
    final keys = values.keys.toList()..sort();
    final query = keys
        .map(
          (k) => '${Uri.encodeComponent(k)}=${Uri.encodeComponent(values[k]!)}',
        )
        .join('&');
    return {
      ...values,
      'w_rid': md5.convert(utf8.encode(query + key)).toString(),
    };
  }
}
