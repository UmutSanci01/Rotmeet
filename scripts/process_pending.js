/**
 * Local script to process pending user requests stored in Firestore.
 *
 * Usage:
 *   - Install deps: cd scripts && npm install
 *   - Authenticate: set GOOGLE_APPLICATION_CREDENTIALS to service account JSON
 *     or run `gcloud auth application-default login` if using ADC.
 *   - Run: node process_pending.js
 *
 * The script will:
 *  - Find documents in `pending_users` with status == 'pending'
 *  - Create Firebase Auth user via Admin SDK using the provided password
 *  - Write `users/{uid}` doc with { name, role }
 *  - Set custom claim { admin: true } when role === 'admin'
 *  - Update pending doc with status 'processed' or 'error'
 */

const admin = require('firebase-admin');

admin.initializeApp();

const db = admin.firestore();

async function processPending() {
  console.log('Looking for pending users...');
  const snapshot = await db.collection('pending_users').where('status', '==', 'pending').get();
  if (snapshot.empty) {
    console.log('No pending users found.');
    return;
  }

  for (const doc of snapshot.docs) {
    const id = doc.id;
    const data = doc.data();
    const email = data.email;
    const password = data.password;
    const name = data.name;
    const role = data.role || 'user';
    console.log(`Processing ${id} -> ${email} (${role})`);

    try {
      const userRecord = await admin.auth().createUser({
        email: email,
        password: password,
        displayName: name,
      });

      if (role === 'admin') {
        await admin.auth().setCustomUserClaims(userRecord.uid, { admin: true });
      }

      await db.collection('users').doc(userRecord.uid).set({ name: name, role: role });

      await db.collection('pending_users').doc(id).update({
        status: 'processed',
        processedAt: admin.firestore.FieldValue.serverTimestamp(),
        processedUid: userRecord.uid,
      });

      console.log(`Created user ${userRecord.uid} for ${email}`);
    } catch (err) {
      console.error('Error processing', id, err);
      await db.collection('pending_users').doc(id).update({ status: 'error', error: String(err), processedAt: admin.firestore.FieldValue.serverTimestamp() });
    }
  }
}

processPending().then(() => console.log('Done')).catch((e) => { console.error(e); process.exit(1); });
