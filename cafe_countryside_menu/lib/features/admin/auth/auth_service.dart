import 'package:firebase_auth/firebase_auth.dart';

class AuthService {
  final FirebaseAuth _auth;
  const AuthService(this._auth);

  // Flutter Web: opens the Google OAuth popup — no google_sign_in package needed.
  //
  // Always show Google's account chooser (plan 1b, D4). Without it Google
  // silently reuses the browser's last account, so after "Sign out" (e.g. from
  // the Access Denied page) there is no way to sign in with a DIFFERENT account.
  Future<UserCredential> signInWithGoogle() =>
      _auth.signInWithPopup(GoogleAuthProvider()..setCustomParameters({'prompt': 'select_account'}));

  Future<void> signOut() => _auth.signOut();
}
