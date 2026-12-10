import 'dart:convert';
import 'dart:io';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat.dart';

class GatewayConfig {
  String provider; // mock | zarinpal | idpay | zibal
  String merchantId;
  GatewayConfig({this.provider = 'mock', this.merchantId = ''});
}

class Gateway {
  static GatewayConfig config = GatewayConfig();

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    config.provider = prefs.getString('gw_provider') ?? 'mock';
    config.merchantId = prefs.getString('gw_merchant') ?? '';
    try {
      final list = await ChatService.syncLatest('funds', 'funds_cache', 'id');
      for (final m in list) {
        if ('${m['ty'] ?? ''}' == 'gwcfg') {
          final p = '${m['provider'] ?? ''}';
          final mid = '${m['merchant'] ?? ''}';
          if (p.isNotEmpty) config.provider = p;
          if (mid.isNotEmpty) config.merchantId = mid;
        }
      }
    } catch (_) {}
  }

  static Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gw_provider', config.provider);
    await prefs.setString('gw_merchant', config.merchantId);
    await ChatService.post('funds', {
      'ty': 'gwcfg',
      'id': 'gwcfg',
      'provider': config.provider,
      'merchant': config.merchantId,
      't': DateTime.now().millisecondsSinceEpoch,
    });
  }

  static String get label {
    switch (config.provider) {
      case 'zarinpal':
        return 'زرین‌پال';
      case 'idpay':
        return 'آیدی‌پی';
      case 'zibal':
        return 'زیبال';
      default:
        return 'درگاه آزمایشی';
    }
  }

  /// درگاه اختصاصی شورا: لینک مستقیم برای هر صندوق
  static Future<Map<String, String>?> requestViaLink(
      {required String link,
      required int amountToman,
      required String orderId}) async {
    if (link.isEmpty) return null;
    var url = link;
    if (!url.contains('://')) url = 'https://$url';
    return {'url': url, 'ref': 'LINK-$orderId'};
  }

  /// returns {'url': payUrl, 'ref': authority/trackId} or null
  static Future<Map<String, String>?> request(
      {required int amountToman,
      required String orderId,
      required String desc}) async {
    try {
      switch (config.provider) {
        case 'zarinpal':
          final body = jsonEncode({
            'merchant_id': config.merchantId,
            'amount': amountToman,
            'currency': 'IRT',
            'description': desc,
            'callback_url': 'https://bagzadeh.local/callback',
          });
          final r = await _post(
              'https://api.zarinpal.com/pg/v4/payment/request.json', body, {});
          final j = jsonDecode(r) as Map<String, dynamic>;
          final data = j['data'];
          if (data is Map && data['authority'] != null) {
            return {
              'url':
                  'https://www.zarinpal.com/pg/StartPay/${data['authority']}',
              'ref': '${data['authority']}'
            };
          }
          return null;
        case 'idpay':
          final body = jsonEncode({
            'order_id': orderId,
            'amount': amountToman * 10, // ریال
            'desc': desc,
          });
          final r = await _post('https://api.idpay.ir/v1.1/payment', body,
              {'X-API-KEY': config.merchantId, 'Content-Type': 'application/json'});
          final j = jsonDecode(r) as Map<String, dynamic>;
          if (j['link'] != null) {
            return {'url': '${j['link']}', 'ref': '${j['id'] ?? ''}'};
          }
          return null;
        case 'zibal':
          final body = jsonEncode({
            'merchant': config.merchantId,
            'amount': amountToman * 10,
            'callbackUrl': 'https://bagzadeh.local/callback',
            'description': desc,
          });
          final r = await _post('https://gateway.zibal.ir/v1/request', body, {});
          final j = jsonDecode(r) as Map<String, dynamic>;
          if (j['trackId'] != null && (j['result'] ?? 0) == 100) {
            return {
              'url': 'https://gateway.zibal.ir/start/${j['trackId']}',
              'ref': '${j['trackId']}'
            };
          }
          return null;
        default:
          return {'url': 'mock://pay/$orderId/$amountToman', 'ref': 'MOCK-$orderId'};
      }
    } catch (_) {
      return null;
    }
  }

  static Future<bool> verify(
      {required int amountToman,
      required String ref,
      required String orderId}) async {
    try {
      switch (config.provider) {
        case 'zarinpal':
          final body = jsonEncode({
            'merchant_id': config.merchantId,
            'amount': amountToman,
            'currency': 'IRT',
            'authority': ref,
          });
          final r = await _post(
              'https://api.zarinpal.com/pg/v4/payment/verify.json', body, {});
          final j = jsonDecode(r) as Map<String, dynamic>;
          final data = j['data'];
          return data is Map && (data['code'] == 100 || data['ref_id'] != null);
        case 'idpay':
          final body = jsonEncode({'id': ref, 'order_id': orderId});
          final r = await _post('https://api.idpay.ir/v1.1/payment/verify', body,
              {'X-API-KEY': config.merchantId, 'Content-Type': 'application/json'});
          final j = jsonDecode(r) as Map<String, dynamic>;
          return (j['status'] ?? 0) >= 100;
        case 'zibal':
          final body = jsonEncode(
              {'merchant': config.merchantId, 'trackId': int.tryParse(ref) ?? 0});
          final r = await _post('https://gateway.zibal.ir/v1/verify', body, {});
          final j = jsonDecode(r) as Map<String, dynamic>;
          return (j['result'] ?? 0) == 100 || (j['result'] ?? 0) == 201;
        default:
          return ref.startsWith('MOCK-');
      }
    } catch (_) {
      return false;
    }
  }

  static Future<String> _post(
      String url, String body, Map<String, String> headers) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    final req = await client.postUrl(Uri.parse(url));
    headers.forEach((k, v) => req.headers.set(k, v));
    req.write(body);
    final resp = await req.close().timeout(const Duration(seconds: 25));
    final out = await resp.transform(utf8.decoder).join();
    client.close();
    return out;
  }
}
