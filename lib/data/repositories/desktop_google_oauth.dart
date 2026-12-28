import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:url_launcher/url_launcher.dart';

/// Google tokens from [DesktopGoogleOAuth.signIn], for `GoogleAuthProvider.credential`.
typedef GoogleTokens = ({String idToken, String? accessToken});

/// Thrown when the user doesn't finish signing in in the browser.
class DesktopSignInCancelled implements Exception {
  @override
  String toString() => 'Sign-in was cancelled.';
}

/// Google sign-in for Windows, where there's no native Google SDK.
///
/// Opens [_page] (Firebase Hosting, `hosting/public/desktop-signin.html` in the
/// native repo) in the default browser with a loopback port and a nonce. The
/// page signs in with the Firebase JS SDK (the project's own web OAuth client,
/// so nothing to configure here) and navigates to
/// `http://127.0.0.1:<port>/callback#state=…&id_token=…&access_token=…`.
/// The fragment never reaches a server, so [_callbackPage] posts it back to
/// this loopback server, which checks the nonce and hands out the tokens.
class DesktopGoogleOAuth {
  static const _page = 'https://hd-movies-df708.web.app/desktop-signin.html';
  static const _timeout = Duration(minutes: 5);
  static Completer<void>? _pending;

  /// Cancels a sign-in that is waiting for the browser (e.g. the tab was closed).
  static void cancel() {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete();
  }

  static Future<GoogleTokens> signIn() async {
    cancel();
    final cancelled = _pending = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    try {
      final state = _randomString(32);
      final url = Uri.parse(_page).replace(queryParameters: {'port': '${server.port}', 'state': state});
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        throw StateError('Could not open the browser.');
      }
      return await Future.any([
        _waitForTokens(server, state),
        cancelled.future.then<GoogleTokens>((_) => throw DesktopSignInCancelled()),
      ]).timeout(_timeout, onTimeout: () => throw DesktopSignInCancelled());
    } finally {
      if (identical(_pending, cancelled)) _pending = null;
      await server.close(force: true);
    }
  }

  static Future<GoogleTokens> _waitForTokens(HttpServer server, String state) async {
    await for (final request in server) {
      final response = request.response;
      if (request.method == 'GET' && request.uri.path == '/callback') {
        response.headers.contentType = ContentType.html;
        response.write(_callbackPage);
        await response.close();
        continue;
      }
      if (request.method == 'POST' && request.uri.path == '/token') {
        final params = Uri.splitQueryString(await utf8.decoder.bind(request).join());
        final idToken = params['id_token'] ?? '';
        if (params['state'] != state || idToken.isEmpty) {
          response.statusCode = HttpStatus.badRequest;
          response.write('This sign-in link has expired. Start again from the app.');
          await response.close();
          continue;
        }
        response.write('Signed in. You can close this tab and return to 1HD Movies.');
        await response.close();
        final accessToken = params['access_token'];
        return (idToken: idToken, accessToken: (accessToken ?? '').isEmpty ? null : accessToken);
      }
      response.statusCode = HttpStatus.notFound;
      await response.close();
    }
    throw DesktopSignInCancelled();
  }

  /// Sends the fragment to `/token` and drops it from the address bar/history.
  static const _callbackPage = '''<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>1HD Movies</title></head>
<body style="background:#000;color:#fff;font:17px system-ui,sans-serif;display:flex;align-items:center;justify-content:center;min-height:90vh;text-align:center">
<p id="msg">Signing in…</p>
<script>
  var data = location.hash.slice(1);
  history.replaceState(null, "", "/callback");
  fetch("/token", { method: "POST", body: data })
    .then(function (r) { return r.text(); })
    .then(function (t) { document.getElementById("msg").textContent = t; })
    .catch(function () { document.getElementById("msg").textContent = "The app is no longer waiting. Start again from the app."; });
</script>
</body></html>''';

  static String _randomString(int length) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';
    final random = Random.secure();
    return List.generate(length, (_) => chars[random.nextInt(chars.length)]).join();
  }
}
