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

  static const android = FirebaseOptions(
    apiKey: 'AIzaSyAaJL-7SDKyDJB6cdr6LC8nJ5Qwro3Ls9w',
    appId: '1:917378827850:android:c549304cf72012cc6448b3',
    messagingSenderId: '917378827850',
    projectId: 'familypettracker-202612',
    storageBucket: 'familypettracker-202612.firebasestorage.app',
  );

  static const ios = FirebaseOptions(
    apiKey: 'AIzaSyA63-SsbuCnud1c4S1BP8NFwKftmNk_E8c',
    appId: '1:917378827850:ios:16834fc36dc61f626448b3',
    messagingSenderId: '917378827850',
    projectId: 'familypettracker-202612',
    storageBucket: 'familypettracker-202612.firebasestorage.app',
    iosClientId: '917378827850-aurrc4i254hqt45vh7lb7fjd1lr114np.apps.googleusercontent.com',
    iosBundleId: 'com.knarrstudio.pettracker',
  );
}
