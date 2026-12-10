/// The menu app's own DEV project (`cafe-countryside-menu-dev`). Used only by a
/// build made with `--dart-define=MENU_DEV=true` (scripts/build-dev.ps1); every
/// other build uses `firebase_options.dart`, the live project.
library;

import 'package:firebase_core/firebase_core.dart';

const bool kMenuDev = bool.fromEnvironment('MENU_DEV');

const FirebaseOptions kDevWebOptions = FirebaseOptions(
  apiKey: 'AIzaSyCR-Ca4ySuUaZhPic0j_1V8_tsHKkzNwL0',
  appId: '1:426440349134:web:b28ecae37bc9ece26ec79f',
  messagingSenderId: '426440349134',
  projectId: 'cafe-countryside-menu-dev',
  authDomain: 'cafe-countryside-menu-dev.firebaseapp.com',
  storageBucket: 'cafe-countryside-menu-dev.firebasestorage.app',
);
