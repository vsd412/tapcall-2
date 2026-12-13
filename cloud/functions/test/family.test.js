const test = require('node:test');
const assert = require('node:assert/strict');
const {initializeApp, deleteApp} = require('firebase/app');
const {getAuth, connectAuthEmulator, signInAnonymously} = require('firebase/auth');
const {getFunctions, connectFunctionsEmulator, httpsCallable} = require('firebase/functions');
const {getFirestore, connectFirestoreEmulator, setDoc, getDocFromServer, doc, collection,
  updateDoc, serverTimestamp, disableNetwork, enableNetwork, getDocs, orderBy, query} = require('firebase/firestore');

async function phone(t, name) {
  const app = initializeApp({projectId:'demo-tapcall', apiKey:'demo-key'}, name);
  t.after(() => deleteApp(app));
  const auth = getAuth(app);
  connectAuthEmulator(auth, 'http://127.0.0.1:9099', {disableWarnings:true});
  const db = getFirestore(app);
  connectFirestoreEmulator(db, '127.0.0.1', 8080);
  const fn = getFunctions(app);
  connectFunctionsEmulator(fn, '127.0.0.1', 5001);
  const {user} = await signInAnonymously(auth);
  const ref = doc(db, 'devices', user.uid);
  return {db, ref, call:httpsCallable(fn,'familyLink'),
    link:async () => (await getDocFromServer(ref)).data().link};
}

test('consent, offline delivery, immutable receipts, isolation and revocation', async t => {
  const [a,b,c] = await Promise.all(['senior','caregiver','other'].map(name => phone(t,name)));
  await assert.rejects(setDoc(a.ref, {link:{role:'caregiver'}}), {code:'permission-denied'});
  await a.call({action:'invite'});
  const {code} = await a.link();
  assert.match(code, /^\d{12}$/);
  await b.call({action:'claim',code});
  await assert.rejects(c.call({action:'claim',code}));
  const {pin, pair:before} = await b.link();
  assert.equal(before, undefined);
  await assert.rejects(b.call({action:'approve',pin}));
  await assert.rejects(a.call({action:'approve',pin:'000000'}));
  await a.call({action:'approve',pin});
  const {pair} = await b.link();
  assert.ok(pair && pair === (await a.link()).pair);
  const path = 'pairs/' + pair + '/messages';
  const ref = doc(collection(b.db,path));
  const senior = doc(a.db, ref.path);
  const msg = {body:'Hello',sent:serverTimestamp()};
  await assert.rejects(setDoc(senior,msg), {code:'permission-denied'});
  await disableNetwork(b.db);
  const send = setDoc(ref,msg);
  assert.equal((await getDocFromServer(senior)).exists(),false);
  await enableNetwork(b.db);
  await send;
  await setDoc(doc(collection(b.db,path)),{...msg,body:'Next'});
  const list = await getDocs(query(collection(a.db,path),orderBy('sent')));
  assert.deepEqual(list.docs.map(d=>d.data().body),['Hello','Next']);
  await assert.rejects(getDocFromServer(doc(c.db,ref.path)),{code:'permission-denied'});
  await assert.rejects(updateDoc(ref,{shown:serverTimestamp()}), {code:'permission-denied'});
  await assert.rejects(updateDoc(senior,{confirmed:serverTimestamp()}), {code:'permission-denied'});
  for (const key of ['received','shown','played','confirmed']) {
    await updateDoc(senior,{[key]:serverTimestamp()});
    assert.ok((await getDocFromServer(ref)).data()[key]);
  }
  await assert.rejects(updateDoc(senior,{confirmed:serverTimestamp()}),{code:'permission-denied'});
  // Exercise the scheduled function only against the loopback emulator.
  process.env.GCLOUD_PROJECT = 'demo-tapcall';
  process.env.FIRESTORE_EMULATOR_HOST = '127.0.0.1:8080';
  process.env.FUNCTIONS_EMULATOR = 'true';
  const backend = require('../index');
  const {getFirestore: admin, Timestamp} = require('firebase-admin/firestore');
  const server = admin();
  t.after(() => server.terminate());
  const second = list.docs[1].ref;
  for (const id of [ref.id,second.id]) {
    await server.collection('reminders').doc(pair + '_' + id)
      .set({id,pair,due:Timestamp.fromMillis(1)});
  }
  await backend.checkFamilyMessages.run({});
  assert.equal((await getDocFromServer(ref)).data().overdue,undefined);
  const marked = (await getDocFromServer(second)).data().overdue;
  assert.ok(marked);
  await backend.checkFamilyMessages.run({});
  assert.ok(marked.isEqual((await getDocFromServer(second)).data().overdue));
  await b.call({action:'cancel'});
  assert.deepEqual(await a.link(),{});
  await assert.rejects(getDocFromServer(senior),{code:'permission-denied'});
});
