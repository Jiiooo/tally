import 'package:google_sign_in/google_sign_in.dart';

import '../core/env.dart';

Future<void>? _init;

/// `GoogleSignIn.initialize` hanya boleh sekali, dipakai login dan Gmail.
Future<void> ensureGoogleSignInInitialized() {
  return _init ??= GoogleSignIn.instance
      .initialize(serverClientId: Env.googleWebClientId)
      .catchError((Object e) {
    _init = null;
    throw e;
  });
}
