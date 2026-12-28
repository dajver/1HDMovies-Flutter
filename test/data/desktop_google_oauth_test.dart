import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/repositories/desktop_google_oauth.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// Stands in for the browser: records the URL the app opens.
class _FakeLauncher extends UrlLauncherPlatform {
  final opened = Completer<Uri>();

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.complete(Uri.parse(url));
    return true;
  }
}

void main() {
  late _FakeLauncher launcher;
  setUp(() => UrlLauncherPlatform.instance = launcher = _FakeLauncher());

  Future<HttpClientResponse> post(int port, String body) async {
    final request = await HttpClient().post('127.0.0.1', port, '/token');
    request.write(body);
    return request.close();
  }

  test('opens the hosted sign-in page and returns the tokens posted back with the right state', () async {
    final result = DesktopGoogleOAuth.signIn();
    final url = await launcher.opened.future;
    expect(url.host, 'hd-movies-df708.web.app');
    expect(url.path, '/desktop-signin.html');
    final port = int.parse(url.queryParameters['port']!);
    final state = url.queryParameters['state']!;

    // The callback page is served to the browser.
    final page = await (await HttpClient().get('127.0.0.1', port, '/callback')).close();
    expect(page.statusCode, 200);

    // A wrong nonce is rejected and the app keeps waiting.
    expect((await post(port, 'state=nope&id_token=evil')).statusCode, 400);

    final ok = await post(port, 'state=$state&id_token=ID&access_token=AT');
    expect(ok.statusCode, 200);
    final tokens = await result;
    expect(tokens.idToken, 'ID');
    expect(tokens.accessToken, 'AT');
  });

  test('cancel stops waiting', () async {
    final result = DesktopGoogleOAuth.signIn();
    await launcher.opened.future;
    DesktopGoogleOAuth.cancel();
    await expectLater(result, throwsA(isA<DesktopSignInCancelled>()));
  });
}
