
import * as functions from "firebase-functions";
import * as admin from "firebase-admin";
import {TextToSpeechClient} from "@google-cloud/text-to-speech";
import {credential} from "firebase-admin";
import {v4 as uuidv4} from "uuid";
import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {setGlobalOptions} from "firebase-functions/v2";

admin.initializeApp({
  credential: credential.applicationDefault(),
  storageBucket: "vawmelvh123ocsh7uvfuwvofpvdver.firebasestorage.app",
});

const ttsClient = new TextToSpeechClient();

setGlobalOptions({maxInstances: 10});

interface TtsData {
  name?: string;
  voice?: string;
}

export const synthesizeUserTts = functions.https.onCall(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  async (rawData: any, context: any) => {
    const data = rawData as TtsData;

    const userId = context.auth ? context.auth.uid : "anonymous";
    const userName = data.name || "user";

    const text = `<speak>
    <prosody rate="92%" pitch="-3st">

      <break time="500ms"/>
      हेलो…
      <break time="400ms"/>

      क्या मैं <emphasis level="moderate">${userName}</emphasis>
      से बात कर रहा हूँ?
      <break time="800ms"/>

      मैं इंस्पेक्टर शर्मा,
      <break time="300ms"/>
      सिटी पुलिस कंट्रोल रूम से बोल रहा हूँ।
      <break time="900ms"/>

      आपने जो आपातकालीन संपर्क दिया था,
      <break time="300ms"/>
      उसके माध्यम से हमें आपका नंबर मिला है।
      <break time="700ms"/>

      हमें आपकी सुरक्षा को लेकर
      <emphasis level="moderate">एक महत्वपूर्ण सूचना</emphasis> प्राप्त हुई है।
      <break time="900ms"/>

      मैडम,
      <break time="300ms"/>
      आप इस समय जहाँ भी हैं,
      <break time="300ms"/>
      कृपया वहाँ से
      <emphasis level="strong">तुरंत बाहर निकल जाएँ।</emphasis>
      <break time="1s"/>

      यह कॉल आपकी सुरक्षा के लिए है।
      <break time="600ms"/>

      किसी भी असुरक्षित
      या अनजान स्थान पर रुकना
      इस समय ठीक नहीं है।
      <break time="900ms"/>

      हमें आपकी
      <emphasis level="moderate">लाइव लोकेशन</emphasis>
      लगातार मिल रही है,
      <break time="300ms"/>
      इसलिए घबराने की आवश्यकता नहीं है।
      <break time="900ms"/>

      आपके क्षेत्र के लिए
      <break time="300ms"/>
      एक पुलिस गश्ती वाहन
      पहले ही भेज दिया गया है।
      <break time="1s"/>

      वह वाहन
      <emphasis level="moderate">पाँच से सात मिनट</emphasis>
      में आपके पास पहुँच जाएगा।
      <break time="900ms"/>

      आप कृपया किसी खुले
      और दिखाई देने वाले स्थान पर चली जाएँ —
      <break time="400ms"/>
      जैसे सड़क,
      दुकान
      या गेट के पास।
      <break time="900ms"/>

      यदि आपके साथ कोई व्यक्ति है
      और आप असहज महसूस कर रही हैं,
      <break time="400ms"/>
      तो फोन को
      <emphasis level="strong">स्पीकर पर ही रखें।</emphasis>
      <break time="900ms"/>

      आपको किसी को
      कोई स्पष्टीकरण देने की आवश्यकता नहीं है।
      <break time="900ms"/>

      मैडम,
      <break time="300ms"/>
      आप सुरक्षित हैं,
      लेकिन कृपया
      हमारे निर्देशों का पालन करें।
      <break time="1s"/>

      अभी तुरंत
      अपनी वर्तमान जगह से बाहर आएँ।
      <break time="900ms"/>

      गश्ती वाहन का नंबर
      आपको संदेश के माध्यम से मिल जाएगा।
      <break time="800ms"/>

      उसके पहुँचते ही
      आप सीधे उसके पास चली जाएँ।
      <break time="1s"/>

      चिंता न करें।
      <break time="400ms"/>

      पुलिस आपके साथ है।
      <break time="1.2s"/>

      मैं लाइन पर हूँ…
      <break time="800ms"/>

      जैसे ही आप बाहर पहुँचें,
      मुझे बताइए।

    </prosody>
</speak>`;

    const request = {
      input: {ssml: text},
      voice: {languageCode: "hi-IN", name: "hi-IN-Neural2-B"},
      audioConfig: {audioEncoding: "MP3" as const},
    };

    // IMPORTANT: The `file.save` method and/or underlying storage operations
    // may require the "Service Account Token Creator" role
    // (roles/iam.serviceAccountTokenCreator) on the App Engine default
    // service account to successfully sign blobs.
    // If you see "Permission 'iam.serviceAccounts.signBlob' denied",
    // grant this role.
    try {
      const [response] = await ttsClient.synthesizeSpeech(request);
      const audioContent = response.audioContent;

      if (audioContent) {
        const bucket = admin.storage().bucket();
        const filePath = `user_tts/${userId}/call.mp3`;
        const file = bucket.file(filePath);

        const downloadToken = uuidv4();

        await file.save(Buffer.from(audioContent), {
          // Disable resumable uploads to avoid signing requirement
          resumable: false,
          metadata: {
            contentType: "audio/mpeg",
            metadata: {
              firebaseStorageDownloadTokens: downloadToken,
            },
          },
        });

        await admin.firestore().collection("users").doc(userId).set({
          ttsGenerated: true,
        }, {merge: true});

        await file.setMetadata({
          metadata: {
            firebaseStorageDownloadTokens: downloadToken,
          },
        });

        const downloadUrl =
          `https://firebasestorage.googleapis.com/v0/b/${bucket.name}/o/` +
          encodeURIComponent(filePath) +
          `?alt=media&token=${downloadToken}`;

        return {downloadUrl};
      } else {
        throw new functions.https.HttpsError(
          "internal",
          "Could not synthesize speech."
        );
      }
    } catch (error) {
      console.error(error);
      throw new functions.https.HttpsError(
        "internal",
        "An error occurred while processing the request."
      );
    }
  });

type SosAlert = {
  girlUid: string;
  girlName: string;
  guardianUids: string[];
  location?: {lat: number; lng: number};
};

type TokenDoc = {
  token?: string;
};

/**
 * Chunk an array into equally sized chunks.
 * @param {Array<*>} arr Input array.
 * @param {number} size Chunk size.
 * @return {Array<Array<*>>} Chunked array.
 */
function chunk<T>(arr: T[], size: number): T[][] {
  const res: T[][] = [];
  for (let i = 0; i < arr.length; i += size) {
    res.push(arr.slice(i, i + size));
  }
  return res;
}

/**
 * Best-effort cleanup of invalid device tokens.
 * Tokens are stored in users/{uid}/tokens docs and include field {token}.
 * @param {string[]} tokens Invalid tokens to delete.
 * @return {Promise<void>} Resolves when cleanup completes.
 */
async function cleanupInvalidTokens(tokens: string[]): Promise<void> {
  if (!tokens.length) return;

  const db = admin.firestore();
  const refs: FirebaseFirestore.DocumentReference[] = [];

  for (const t of tokens) {
    try {
      const cg = await db.collectionGroup("tokens").where(
        "token", "==", t).get();
      cg.docs.forEach((d) => refs.push(d.ref));
    } catch (e) {
      // ignore
      console.warn("cleanupInvalidTokens query failed:", e);
    }
  }

  for (const group of chunk(refs, 400)) {
    const b = db.batch();
    group.forEach((r) => b.delete(r));
    await b.commit();
  }
}

export const onSosAlertCreate = onDocumentCreated(
  "sos_alerts/{id}",
  async (event) => {
    const snap = event.data;
    if (!snap) return;

    const data = (snap.data() || {}) as Partial<SosAlert>;

    const girlUid = String(data.girlUid || "").trim();
    const girlName = String(data.girlName || "").trim();

    const guardianUids = Array.isArray(data.guardianUids) ?
      data.guardianUids
        .map((x) => String(x).trim())
        .filter((x) => x.length > 0) :
      [];

    if (!girlUid || !girlName || guardianUids.length === 0) {
      console.log(
        "Invalid sos_alert payload, skipping",
        data,
      );
      return;
    }
    console.log(
      `SOS document created by ${girlUid} (${girlName}), ` +
      `guardians=${guardianUids.length}`,
    );

    const loc = data.location as {lat?: number; lng?: number} | undefined;

    const db = admin.firestore();
    const tokenSet = new Set<string>();

    for (const guardianUid of guardianUids) {
      try {
        const tokenSnap = await db
          .collection("users")
          .doc(guardianUid)
          .collection("tokens")
          .get();

        tokenSnap.docs.forEach((d) => {
          const td = (d.data() || {}) as TokenDoc;
          const token = String(td.token || "").trim();
          if (token) tokenSet.add(token);
        });
      } catch (e) {
        console.warn("Failed to fetch tokens for guardian", guardianUid, e);
      }
    }

    const tokens = Array.from(tokenSet);
    if (tokens.length === 0) {
      console.log("No guardian tokens found; skipping push");
      return;
    }
    console.log(
      `Collected ${tokens.length} unique FCM tokens for guardians`,
    );

    const title = "SOS Alert";
    const body = `${girlName} needs help!`;

    const dataPayload: Record<string, string> = {
      type: "sos",
      girlUid: girlUid,
      girlName: girlName,
    };

    if (loc?.lat != null && loc?.lng != null) {
      dataPayload.lat = String(loc.lat);
      dataPayload.lng = String(loc.lng);
    }

    for (const batchTokens of chunk(tokens, 500)) {
      try {
        console.log(`Sending FCM batch of ${batchTokens.length} tokens`);
        const res = await admin.messaging().sendEachForMulticast({
          tokens: batchTokens,
          notification: {title: title, body: body},
          data: dataPayload,
          android: {
            priority: "high",
            notification: {
              channelId: "sos_alerts",
              priority: "max",
              visibility: "public",
              sound: "default",
            },
          },
          apns: {
            payload: {
              aps: {
                alert: {title: title, body: body},
                sound: "default",
              },
            },
          },
        });
        console.log(
          `FCM batch result: success=${res.successCount} ` +
          `failure=${res.failureCount}`,
        );

        const invalid: string[] = [];
        res.responses.forEach((r, idx) => {
          if (!r.success) {
            const code = r.error?.code ? String(r.error.code) : "";
            if (code.includes("registration-token-not-registered") ||
                code.includes("invalid-argument")) {
              invalid.push(batchTokens[idx]);
            } else {
              console.warn("FCM send error:", r.error);
            }
          }
        });

        if (invalid.length) {
          await cleanupInvalidTokens(invalid);
        }
      } catch (e) {
        console.error("FCM batch send failed:", e);
      }
    }

    try {
      await snap.ref.update({
        processedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // ignore
      console.warn("Failed to update processedAt:", e);
    }
  },
);
