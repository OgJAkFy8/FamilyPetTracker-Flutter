// Reads and writes the shared household in Firebase. The layout is the same as the
// Android app's: households/{id} with a subcollection per kind of record.

import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'models.dart';

class Household {
  final String id, name, inviteCode, ownerUid;
  final List<String> memberUids;

  /// The name each signed-in phone gave when it joined, by account id.
  final Map<String, String> memberNames;
  Household(this.id, this.name, this.inviteCode, this.ownerUid, this.memberUids, this.memberNames);
}

class Repo {
  Repo(this.db);
  final FirebaseFirestore db;

  CollectionReference<Json> get _households => db.collection('households');
  CollectionReference<Json> _col(String hid, String col) => _households.doc(hid).collection(col);

  Stream<List<T>> watch<T>(String hid, String col, FromDoc<T> from) =>
      _col(hid, col).snapshots().map((s) => s.docs.map((d) => parseDoc(d, from)).whereType<T>().toList());

  Stream<Household?> watchHousehold(String hid) => _households.doc(hid).snapshots().map((d) {
    final m = d.data();
    if (m == null) return null;
    return Household(
      d.id,
      (m['name'] as String?) ?? 'Household',
      (m['inviteCode'] as String?) ?? '',
      (m['ownerUid'] as String?) ?? '',
      ((m['memberUids'] as List?) ?? const []).cast<String>(),
      ((m['memberNames'] as Map?) ?? const {}).map((k, v) => MapEntry(k as String, '$v')),
    );
  });

  // Writes don't wait for the server. Firebase keeps them on the phone and sends them
  // when it's online, so saving works without signal.
  void save(String hid, String col, Record r) => _col(hid, col).doc(r.id).set(r.toMap());

  void saveMap(String hid, String col, String id, Json map) => _col(hid, col).doc(id).set(map);

  void saveAll(String hid, String col, Iterable<Record> rs) {
    final batch = db.batch();
    for (final r in rs) {
      batch.set(_col(hid, col).doc(r.id), r.toMap());
    }
    batch.commit();
  }

  void delete(String hid, String col, String id) => _col(hid, col).doc(id).delete();

  void deleteAll(String hid, Map<String, Iterable<String>> idsByCol) {
    final batch = db.batch();
    var n = 0;
    idsByCol.forEach((col, ids) {
      for (final id in ids) {
        batch.delete(_col(hid, col).doc(id));
        n++;
      }
    });
    if (n > 0) batch.commit();
  }

  /// A household this account already belongs to, e.g. one made in the Android app.
  Future<String?> findMyHousehold(String uid) async {
    final q = await _households.where('memberUids', arrayContains: uid).limit(1).get();
    return q.docs.isEmpty ? null : q.docs.first.id;
  }

  Future<String> createHousehold(String uid, String name, String myName) async {
    final hid = newId();
    final code = _newInviteCode();
    await _households.doc(hid).set({
      'name': name,
      'ownerUid': uid,
      'memberUids': [uid],
      'memberNames': {uid: _clip(myName)},
      'inviteCode': code,
      'createdAt': nowMs(),
    });
    await db.collection('invites').doc(code).set({'householdId': hid});
    return hid;
  }

  /// Joins with an invite code. The security rules check the code again, so a
  /// household can only be joined by someone who has its current code.
  Future<String> joinHousehold(String uid, String code, String myName) async {
    final clean = code.trim().toUpperCase();
    final invite = await db.collection('invites').doc(clean).get();
    final hid = invite.data()?['householdId'] as String?;
    if (hid == null) throw Exception("That code wasn't found. Check it and try again.");
    await _households.doc(hid).update({
      'memberUids': FieldValue.arrayUnion([uid]),
      'memberNames.$uid': _clip(myName),
      'joinCode': clean,
    });
    return hid;
  }

  /// Takes this account off the household (not for the head of household).
  Future<void> leaveHousehold(String hid, String uid) => _households.doc(hid).update({
    'memberUids': FieldValue.arrayRemove([uid]),
    'memberNames.$uid': FieldValue.delete(),
  });

  /// Makes a new invite code; the old one stops working. Optionally removes a phone
  /// at the same time, so it can't come back with the code it knew.
  Future<void> newInviteCode(Household h, {String? removeUid}) async {
    final code = _newInviteCode();
    await _households.doc(h.id).update({
      'inviteCode': code,
      if (removeUid != null) 'memberUids': FieldValue.arrayRemove([removeUid]),
      if (removeUid != null) 'memberNames.$removeUid': FieldValue.delete(),
    });
    await db.collection('invites').doc(code).set({'householdId': h.id});
    if (h.inviteCode.isNotEmpty) {
      try {
        await db.collection('invites').doc(h.inviteCode).delete();
      } catch (_) {
        // An old code made by the other app may already be gone.
      }
    }
  }

  String _clip(String s) => s.trim().length > 60 ? s.trim().substring(0, 60) : s.trim();

  String _newInviteCode() {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O or 1/I mix-ups
    final rnd = Random.secure();
    return List.generate(8, (_) => letters[rnd.nextInt(letters.length)]).join();
  }
}
