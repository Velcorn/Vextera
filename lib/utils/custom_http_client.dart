import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/isrg_x1.dart';
import 'package:extera_next/config/isrg_x2.dart';
import 'package:extera_next/utils/platform_infos.dart';

class CustomHttpClient {
  static HttpClient? customHttpClient() {
    if (PlatformInfos.isWeb) return null;

    final context = SecurityContext.defaultContext;

    if (PlatformInfos.isAndroid) {
      try {
        context.setTrustedCertificatesBytes(utf8.encode(ISRG_X1));
        context.setTrustedCertificatesBytes(utf8.encode(ISRG_X2));
      } on TlsException catch (e) {
        if (e.osError != null &&
            e.osError!.message.contains('CERT_ALREADY_IN_HASH_TABLE')) {
        } else {
          rethrow;
        }
      }
    }

    final client = HttpClient(context: context);

    final envHttpProxy = Platform.environment['HTTP_PROXY']?.trim() ?? '';
    final confHttpProxy = AppSettings.httpProxy.value.trim();

    final httpProxy = confHttpProxy.isNotEmpty ? confHttpProxy : envHttpProxy;

    if (httpProxy != '') {
      client.findProxy = (uri) {
        return "PROXY $httpProxy;";
      };
    }

    return client;
  }

  static http.Client createHTTPClient() {
    // On web dart:io HttpClient is not available (Platform._version stub).
    // Use BrowserClient (via http.Client factory) which uses window.fetch.
    if (PlatformInfos.isWeb) return http.Client();
    return IOClient(customHttpClient());
  }
}
