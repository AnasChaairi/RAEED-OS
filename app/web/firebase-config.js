// Firebase project raeed-os, for web push in the service worker (firebase-messaging-sw.js).
// None of this is secret. appId is the WEB app's id (Firebase console → Project settings →
// Your apps → Web), not the Android one. tool/build_web.sh rewrites it in build/web when
// FIREBASE_WEB_APP_ID is given.
self.RAEED_FIREBASE = {
  apiKey: "AIzaSyDTy47JIyqqr0GspVmqi6riWBCJzmf45hY",
  projectId: "raeed-os",
  messagingSenderId: "765815959359",
  appId: "1:765815959359:web:586cea71e09794992e6d8a",
};
