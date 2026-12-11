// Getting into a household: sign in with Google (or join with just a code, for kids
// without a Google account), then create a household or join one with its invite code.

import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:material_ui/material_ui.dart';

import '../firebase_options.dart';
import '../state.dart';

bool _googleReady = false;

Future<void> signInWithGoogle() async {
  final google = GoogleSignIn.instance;
  if (!_googleReady) {
    await google.initialize(clientId: Platform.isIOS ? DefaultFirebaseOptions.ios.iosClientId : null, serverClientId: webClientId);
    _googleReady = true;
  }
  final account = await google.authenticate();
  final idToken = account.authentication.idToken;
  await FirebaseAuth.instance.signInWithCredential(GoogleAuthProvider.credential(idToken: idToken));
}

Future<void> signOut() async {
  try {
    await GoogleSignIn.instance.signOut();
  } catch (_) {}
  await FirebaseAuth.instance.signOut();
}

String friendlyError(Object e) {
  if (e is GoogleSignInException && e.code == GoogleSignInExceptionCode.canceled) return 'Sign-in was canceled.';
  if (e is FirebaseException && e.code == 'permission-denied') return "That household couldn't be opened. Ask for a new invite code.";
  final s = e.toString();
  return s.startsWith('Exception: ') ? s.substring(11) : s;
}

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});
  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  bool busy = false;
  String? error;
  final code = TextEditingController();
  final myName = TextEditingController();

  @override
  void dispose() {
    code.dispose();
    myName.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await f();
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 32),
          const Text('🐾', textAlign: TextAlign.center, style: TextStyle(fontSize: 64)),
          Text('Pet Tracker', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          const Text('Track meals, health, meds and vet visits for every pet, shared with the whole family.', textAlign: TextAlign.center),
          const SizedBox(height: 32),
          FilledButton.icon(
            onPressed: busy ? null : () => _run(signInWithGoogle),
            icon: const Icon(Icons.login),
            label: const Text('Sign in with Google'),
          ),
          const SizedBox(height: 32),
          const Divider(),
          const SizedBox(height: 16),
          Text('No Google account?', style: Theme.of(context).textTheme.titleMedium),
          const Text('Kids can join with the invite code from Settings on a parent\'s phone.'),
          const SizedBox(height: 12),
          TextField(
            controller: myName,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Your name', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: code,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Invite code', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: busy
                ? null
                : () => _run(() async {
                    if (myName.text.trim().isEmpty) throw Exception('Type your name first.');
                    if (code.text.trim().isEmpty) throw Exception('Type the invite code first.');
                    final cred = await FirebaseAuth.instance.signInAnonymously();
                    try {
                      final hid = await ref.read(repoProvider).joinHousehold(cred.user!.uid, code.text, myName.text);
                      ref.read(householdIdProvider.notifier).set(hid);
                    } catch (e) {
                      await cred.user?.delete();
                      rethrow;
                    }
                  }),
            child: const Text('Join with code'),
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
        ],
      ),
    ),
  );
}

class HouseholdSetupScreen extends ConsumerStatefulWidget {
  const HouseholdSetupScreen({super.key});
  @override
  ConsumerState<HouseholdSetupScreen> createState() => _HouseholdSetupScreenState();
}

class _HouseholdSetupScreenState extends ConsumerState<HouseholdSetupScreen> {
  bool busy = true;
  String? error;
  final name = TextEditingController(text: 'Our pets');
  final code = TextEditingController();

  @override
  void initState() {
    super.initState();
    _findExisting();
  }

  @override
  void dispose() {
    name.dispose();
    code.dispose();
    super.dispose();
  }

  /// Opens the household this account is already in, such as one made in the Android app.
  Future<void> _findExisting() async {
    try {
      final uid = FirebaseAuth.instance.currentUser!.uid;
      final hid = await ref.read(repoProvider).findMyHousehold(uid);
      if (hid != null) ref.read(householdIdProvider.notifier).set(hid);
    } catch (e) {
      error = friendlyError(e);
    }
    if (mounted) setState(() => busy = false);
  }

  String get _myName {
    final u = FirebaseAuth.instance.currentUser;
    return u?.displayName ?? u?.email ?? 'Phone';
  }

  Future<void> _run(Future<String> Function(String uid) f) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final hid = await f(FirebaseAuth.instance.currentUser!.uid);
      ref.read(householdIdProvider.notifier).set(hid);
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = ref.read(repoProvider);
    final user = FirebaseAuth.instance.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Your household'),
        actions: [TextButton(onPressed: signOut, child: const Text('Sign out'))],
      ),
      body: busy
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text('Signed in as ${user?.email ?? user?.displayName ?? 'guest'}'),
                const SizedBox(height: 24),
                Text('Join your family', style: Theme.of(context).textTheme.titleLarge),
                const Text('Get the invite code from Settings on a phone that already uses the app.'),
                const SizedBox(height: 8),
                TextField(
                  controller: code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Invite code', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                FilledButton(onPressed: () => _run((uid) => repo.joinHousehold(uid, code.text, _myName)), child: const Text('Join')),
                const SizedBox(height: 32),
                const Divider(),
                const SizedBox(height: 16),
                Text('Or start a new household', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 8),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Household name', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () => _run((uid) => repo.createHousehold(uid, name.text.trim().isEmpty ? 'Our pets' : name.text.trim(), _myName)),
                  child: const Text('Create household'),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
    );
  }
}
