// Firebase settings for the shared household project (familypettracker-202612).
// The Android and iPhone apps registered as com.knarrstudio.pettracker each get their
// own appId; the rest is shared with the Android (Kotlin) app.

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

/// The "Web client" from Firebase, used by Google sign-in to talk to Firebase.
const webClientId = '917378827850-ths6k92mg00fljen2ubu6sorm29641vh.apps.googleusercontent.com';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform => switch (defaultTargetPlatform) {
        TargetPlatform.iOS => ios,
        _ => android,
      };

  // TODO: replace appId with the one for com.knarrstudio.pettracker once it's registered.
  static const android = FirebaseOptions(
    apiKey: 'AIzaSyAaJL-7SDKyDJB6cdr6LC8nJ5Qwro3Ls9w',
    appId: '1:917378827850:android:85267d2a677590f46448b3',
    messagingSenderId: '917378827850',
    projectId: 'familypettracker-202612',
    storageBucket: 'familypettracker-202612.firebasestorage.app',
  );

  // TODO: fill in from GoogleService-Info.plist once the iPhone app is registered.
  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyAaJL-7SDKyDJB6cdr6LC8nJ5Qwro3Ls9w',
    appId: '1:917378827850:ios:0000000000000000000000',
    messagingSenderId: '917378827850',
    projectId: 'familypettracker-202612',
    storageBucket: 'familypettracker-202612.firebasestorage.app',
    iosClientId: null,
    iosBundleId: 'com.knarrstudio.pettracker',
  );
}
