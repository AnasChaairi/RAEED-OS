// Firebase project raeed-os, for web push in the service worker (firebase-messaging-sw.js).
// None of this is secret. appId is the WEB app's id (Firebase console → Project settings →
// Your apps → Web), not the Android one. tool/build_web.sh rewrites this file in build/web
// from FIREBASE_WEB_APP_ID, so the copy here may stay empty.
self.RAEED_FIREBASE = {
  apiKey: "AIzaSyDTy47JIyqqr0GspVmqi6riWBCJzmf45hY",
  projectId: "raeed-os",
  messagingSenderId: "765815959359",
  appId: "",
};
