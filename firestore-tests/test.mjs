import { initializeTestEnvironment, assertSucceeds, assertFails } from '@firebase/rules-unit-testing';
import { readFileSync } from 'node:fs';
import { doc, getDoc, setDoc, updateDoc, deleteDoc, collection, getDocs, query, where, arrayUnion, arrayRemove, deleteField } from 'firebase/firestore';

const env = await initializeTestEnvironment({
  projectId: 'demo-pets',
  firestore: { rules: readFileSync('../firestore.rules', 'utf8'), host: '127.0.0.1', port: 8080 },
});
const google = (uid) => env.authenticatedContext(uid, { firebase: { sign_in_provider: 'google.com' } }).firestore();
const guest = (uid) => env.authenticatedContext(uid, { firebase: { sign_in_provider: 'anonymous' } }).firestore();
const nobody = env.unauthenticatedContext().firestore();

let pass = 0, fail = 0;
async function check(name, p) {
  try { await p; pass++; console.log('ok   ', name); } catch (e) { fail++; console.log('FAIL ', name, '-', e.message.split('\n')[0]); }
}

const HID = 'h1', CODE = 'ABCD2345';
const dad = google('dad'), kid = guest('kid'), mallory = google('mallory'), anon = guest('anon2');

// Setup through the rules, like the app does.
await check('head creates household', assertSucceeds(setDoc(doc(dad, 'households', HID), { name: 'Our pets', ownerUid: 'dad', memberUids: ['dad'], memberNames: { dad: 'Dad' }, inviteCode: CODE, createdAt: 1 })));
await check('head publishes the invite', assertSucceeds(setDoc(doc(dad, 'invites', CODE), { householdId: HID })));
await check('guest cannot start a household', assertFails(setDoc(doc(anon, 'households', 'h2'), { name: 'x', ownerUid: 'anon2', memberUids: ['anon2'], inviteCode: 'ZZZZZZZZ', createdAt: 1 })));
await check('cannot create a household owned by someone else', assertFails(setDoc(doc(mallory, 'households', 'h3'), { name: 'x', ownerUid: 'dad', memberUids: ['mallory'], inviteCode: 'ZZZZZZZZ', createdAt: 1 })));
await check('cannot publish a code for a household you do not head', assertFails(setDoc(doc(mallory, 'invites', 'EVILCODE'), { householdId: HID })));
await check('signed-out user cannot look up a code', assertFails(getDoc(doc(nobody, 'invites', CODE))));
await check('nobody can list invite codes', assertFails(getDocs(collection(mallory, 'invites'))));

// Outsiders
await check('outsider cannot read household', assertFails(getDoc(doc(mallory, 'households', HID))));
await check('outsider cannot read pets', assertFails(getDocs(collection(mallory, 'households', HID, 'pets'))));
await check('outsider cannot write meals', assertFails(setDoc(doc(mallory, 'households', HID, 'meals', 'm1'), { petId: 'p' })));
await check('outsider cannot join without the code', assertFails(updateDoc(doc(mallory, 'households', HID), { memberUids: arrayUnion('mallory') })));
await check('outsider cannot join with a wrong code', assertFails(updateDoc(doc(mallory, 'households', HID), { memberUids: arrayUnion('mallory'), joinCode: 'WRONG123' })));
await check('outsider cannot add someone else', assertFails(updateDoc(doc(mallory, 'households', HID), { memberUids: arrayUnion('eve'), joinCode: CODE })));
await check('joiner cannot also take over ownership', assertFails(updateDoc(doc(mallory, 'households', HID), { memberUids: arrayUnion('mallory'), joinCode: CODE, ownerUid: 'mallory' })));
await check('signed-out user cannot read', assertFails(getDoc(doc(nobody, 'households', HID))));

// Kid joins with the code
await check('kid looks up the code', assertSucceeds(getDoc(doc(kid, 'invites', CODE))));
await check('kid joins with the code', assertSucceeds(updateDoc(doc(kid, 'households', HID), { memberUids: arrayUnion('kid'), joinCode: CODE, 'memberNames.kid': 'Maya' })));
await check('kid reads pets', assertSucceeds(getDocs(collection(kid, 'households', HID, 'pets'))));
await check('kid logs a meal', assertSucceeds(setDoc(doc(kid, 'households', HID, 'meals', 'm1'), { petId: 'p', quartersEaten: 2, notes: '' })));
await check('kid logs a walk', assertSucceeds(setDoc(doc(kid, 'households', HID, 'walks', 'w1'), { petId: 'p', minutes: 20, meters: 1500, notes: '' })));
await check('kid logs a reminder', assertSucceeds(setDoc(doc(kid, 'households', HID, 'reminders', 'r1'), { title: 'Pill', timeMillis: 1 })));
await check('kid checks off a chore', assertSucceeds(setDoc(doc(kid, 'households', HID, 'chore_marks', 'cm1'), { choreId: 'c1', day: '2026-12-13', mark: 'DONE', notes: '' })));
await check('kid cannot hand out chores', assertFails(setDoc(doc(kid, 'households', HID, 'chores', 'c1'), { name: 'Nothing', kind: 'CUSTOM' })));
await check('kid cannot add a pet', assertFails(setDoc(doc(kid, 'households', HID, 'pets', 'p1'), { name: 'Fake' })));
await check('kid cannot change family', assertFails(setDoc(doc(kid, 'households', HID, 'members', 'x'), { name: 'X' })));
await check('kid cannot rename household', assertFails(updateDoc(doc(kid, 'households', HID), { name: 'Mine' })));
await check('kid cannot change invite code', assertFails(updateDoc(doc(kid, 'households', HID), { inviteCode: 'KIDCODE1' })));
await check('kid cannot remove dad', assertFails(updateDoc(doc(kid, 'households', HID), { memberUids: arrayRemove('dad') })));
await check('kid cannot make themselves head', assertFails(updateDoc(doc(kid, 'households', HID), { ownerUid: 'kid' })));
await check('kid cannot write to an unknown collection', assertFails(setDoc(doc(kid, 'households', HID, 'secrets', 's'), { a: 1 })));
await check('kid cannot write a huge note', assertFails(setDoc(doc(kid, 'households', HID, 'meals', 'm2'), { petId: 'p', notes: 'x'.repeat(5000) })));
await check('kid cannot delete household', assertFails(deleteDoc(doc(kid, 'households', HID))));

// Head of household
await check('head adds a pet', assertSucceeds(setDoc(doc(dad, 'households', HID, 'pets', 'p1'), { name: 'Frankie', species: 'Cat' })));
await check('head adds a chore', assertSucceeds(setDoc(doc(dad, 'households', HID, 'chores', 'c1'), { name: '', kind: 'FEED', petId: 'p1', stationId: null, assignees: 'kid', rotate: 'NONE', weekdays: '1234567', dueMinutes: 420, graceMinutes: 120, points: 2, createdAt: 1 })));
await check('head moves someone into Chores', assertSucceeds(setDoc(doc(dad, 'households', HID, 'members', 'k'), { name: 'Maya', chores: true })));
await check('head finds household by membership', assertSucceeds(getDocs(query(collection(dad, 'households'), where('memberUids', 'array-contains', 'dad')))));
await check('outsider cannot query for others', assertFails(getDocs(query(collection(mallory, 'households'), where('memberUids', 'array-contains', 'dad')))));
await check('head cannot add a stranger directly', assertFails(updateDoc(doc(dad, 'households', HID), { memberUids: arrayUnion('stranger') })));
await check('head cannot give away the household', assertFails(updateDoc(doc(dad, 'households', HID), { ownerUid: 'kid' })));
await check('head cannot remove themselves', assertFails(updateDoc(doc(dad, 'households', HID), { memberUids: arrayRemove('dad') })));

// Removing a lost phone and changing the code
await check('head removes the kid and makes a new code', assertSucceeds(updateDoc(doc(dad, 'households', HID), { memberUids: arrayRemove('kid'), 'memberNames.kid': deleteField(), inviteCode: 'NEWCODE9' })));
await check('head publishes the new code', assertSucceeds(setDoc(doc(dad, 'invites', 'NEWCODE9'), { householdId: HID })));
await check('head deletes the old code', assertSucceeds(deleteDoc(doc(dad, 'invites', CODE))));
await check('head cannot publish an old code again', assertFails(setDoc(doc(dad, 'invites', CODE), { householdId: HID })));
await check('removed kid cannot read', assertFails(getDocs(collection(kid, 'households', HID, 'meals'))));
await check('removed kid cannot rejoin with old code', assertFails(updateDoc(doc(kid, 'households', HID), { memberUids: arrayUnion('kid'), joinCode: CODE })));

// Leaving
const mom = google('mom');
await check('mom joins with the new code', assertSucceeds(updateDoc(doc(mom, 'households', HID), { memberUids: arrayUnion('mom'), joinCode: 'NEWCODE9' })));
await check('mom leaves', assertSucceeds(updateDoc(doc(mom, 'households', HID), { memberUids: arrayRemove('mom') })));
await check('after leaving mom cannot read', assertFails(getDoc(doc(mom, 'households', HID))));

console.log(`\n${pass} passed, ${fail} failed`);
await env.cleanup();
process.exit(fail ? 1 : 0);
