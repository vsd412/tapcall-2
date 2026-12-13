const {createHash, randomInt, randomUUID} = require('node:crypto');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore, Timestamp} = require('firebase-admin/firestore');
const {getMessaging} = require('firebase-admin/messaging');
const {setGlobalOptions} = require('firebase-functions/v2');
const {onCall, HttpsError} = require('firebase-functions/v2/https');
const {onDocumentCreated} = require('firebase-functions/v2/firestore');
const {onSchedule} = require('firebase-functions/v2/scheduler');

// Keep the existing loopback URL for USB tests. Deploy next to Firestore.
if (process.env.FUNCTIONS_EMULATOR !== 'true') {
  setGlobalOptions({region: 'asia-east2', maxInstances: 4});
}
initializeApp();
const db = getFirestore();
const device = uid => db.collection('devices').doc(uid);
const ticket = code => db.collection('tickets').doc(createHash('sha256').update(code).digest('hex'));
const digits = () => String(randomInt(100000, 1000000));
function check(ok) {
  if (!ok) throw new HttpsError('failed-precondition', 'Check the invitation and pairing state.');
}

// Pair membership is only changed here, never by an individual client.
exports.familyLink = onCall({maxInstances: 4}, async request => {
  if (!request.auth) throw new HttpsError('unauthenticated', 'Authentication required.');
  const uid = request.auth.uid;
  const {action, code, pin, token, language} = request.data || {};
  const me = device(uid);
  if (action === 'register') {
    check(typeof token === 'string' && token.length <= 4096);
    await me.set({token, language: ['en','zh-Hant','zh-Hans'].includes(language) ? language : 'en'}, {merge:true});
    return {};
  }
  return db.runTransaction(async tx => {
    const link = (await tx.get(me)).data()?.link || {};
    const now = Date.now();
    const setLink = (ref, data) => tx.set(ref, {link:data}, {mergeFields:['link']});
    if (action === 'cancel') {
      if (link.peer) {
        const other = device(link.peer);
        const remote = (await tx.get(other)).data()?.link;
        if (remote?.peer === uid && remote.id === link.id) setLink(other, {});
      }
      if (link.code) tx.delete(ticket(link.code));
      setLink(me, {});
      return {};
    }
    if (action === 'approve') {
      check(link.role === 'senior' && link.peer && link.pin === pin && link.expires > now);
      const other = device(link.peer);
      const remote = (await tx.get(other)).data()?.link;
      check(remote?.peer === uid && remote.id === link.id && remote.pin === pin);
      const pair = randomUUID();
      setLink(me, {role:'senior', peer:link.peer, id:pair, pair});
      setLink(other, {role:'caregiver', peer:uid, id:pair, pair});
      tx.set(db.collection('pairs').doc(pair), {senior:uid, caregiver:link.peer});
      return {};
    }
    check(!link.id || link.expires <= now);
    if (action === 'invite') {
      const code = digits() + digits();
      const ref = ticket(code);
      check(!(await tx.get(ref)).exists);
      const expires = now + 10 * 60000;
      const id = randomUUID();
      if (link.code) tx.delete(ticket(link.code));
      tx.create(ref, {uid, id, expires});
      setLink(me, {id, code, expires, role:'senior'});
      return {};
    }
    check(action === 'claim' && typeof code === 'string' && /^\d{12}$/.test(code));
    const ref = ticket(code);
    const offer = (await tx.get(ref)).data();
    check(offer && offer.expires > now && offer.uid !== uid);
    const other = device(offer.uid);
    const old = (await tx.get(other)).data()?.link;
    check(old?.id === offer.id && old.code === code);
    const pending = {pin:digits(), id:offer.id, expires:offer.expires};
    tx.delete(ref);
    setLink(me, {...pending, role:'caregiver', peer:offer.uid});
    setLink(other, {...pending, role:'senior', peer:uid});
    return {};
  });
});

const alerts = {
  en: ['New family message', 'A family message still needs confirmation'],
  'zh-Hant': ['有新的家人留言', '家人尚未確認留言'],
  'zh-Hans': ['有新的家人留言', '家人尚未确认留言']
};

async function notify(pair, role, id) {
  const info = (await db.collection('pairs').doc(pair).get()).data();
  if (!info) return;
  const recipient = (await device(info[role]).get()).data();
  if (recipient?.link?.pair !== pair || !recipient.token) return;
  const body = (alerts[recipient.language] || alerts.en)[role === 'senior' ? 0 : 1];
  // Never send personal content to the lock screen or a push gateway in tests.
  if (process.env.FUNCTIONS_EMULATOR === 'true') return;
  try {
    await getMessaging().send({
      fid:recipient.token,
      notification:{title:'TapCall', body},
      android:{notification:{tag:id}}
    });
  } catch (e) {
    if (e.code !== 'messaging/registration-token-not-registered' &&
        e.code !== 'messaging/invalid-registration-token') throw e;
  }
}

exports.newFamilyMessage = onDocumentCreated({
  document:'pairs/{pair}/messages/{id}', retry:true
}, async event => {
  const {pair, id} = event.params;
  const snap = event.data;
  const due = Timestamp.fromMillis(snap.get('sent').toMillis() + 30 * 60000);
  const ref = db.collection('reminders').doc(pair + '_' + id);
  await ref.create({pair, id, due}).catch(e => { if (e.code !== 6) throw e; });
  if (!(await snap.ref.get()).get('confirmed')) await notify(pair, 'senior', id);
});

exports.checkFamilyMessages = onSchedule('every 5 minutes', async () => {
  const due = await db.collection('reminders').where('due','<=',Timestamp.now()).limit(200).get();
  for (const row of due.docs) {
    const {pair, id} = row.data();
    const ref = db.doc('pairs/' + pair + '/messages/' + id);
    const snap = await ref.get();
    if (snap.exists && !snap.get('confirmed') && !snap.get('overdue')) {
      await notify(pair, 'caregiver', id);
      await ref.update({overdue:Timestamp.now()});
    }
    await row.ref.delete();
  }
});
