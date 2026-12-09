/// Supabase project for RAEED OS (Frankfurt). The publishable key is meant to ship inside
/// the app: what each person can read or write is decided by the database's access rules.
/// Both can be overridden at build time with --dart-define.
abstract final class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://ezqmiwqpiinxuqjvgiye.supabase.co',
  );
  static const supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: 'sb_publishable_5yufcRQeD-d_JTp9LK8CWw_yslKVT1k',
  );

  // Firebase project raeed-os, for push notifications (from google-services.json). Not
  // secret: Firebase's own rules decide what these can do. With all four empty the app runs
  // without notifications.
  static const firebaseApiKey = String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'AIzaSyDTy47JIyqqr0GspVmqi6riWBCJzmf45hY',
  );
  static const firebaseAppId = String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '1:765815959359:android:162d3ce59cbb6d252e6d8a',
  );
  static const firebaseSenderId = String.fromEnvironment('FIREBASE_SENDER_ID', defaultValue: '765815959359');
  static const firebaseProjectId = String.fromEnvironment('FIREBASE_PROJECT_ID', defaultValue: 'raeed-os');

  static bool get pushConfigured =>
      firebaseApiKey != '' && firebaseAppId != '' && firebaseSenderId != '' && firebaseProjectId != '';

  // The web version (iPhone Home Screen app) is its own app in the Firebase project raeed-os:
  // Project settings → Your apps → Web app id, and Cloud Messaging → Web Push certificates →
  // key pair (the VAPID key). Neither is secret. With either empty the web app runs without
  // notifications. The app id is also in web/firebase-config.js, for the service worker.
  static const firebaseWebAppId = String.fromEnvironment(
    'FIREBASE_WEB_APP_ID',
    defaultValue: '1:765815959359:web:586cea71e09794992e6d8a',
  );
  static const firebaseVapidKey = String.fromEnvironment(
    'FIREBASE_VAPID_KEY',
    defaultValue: 'BJk7sgu9AbjQXJZr5XSH-ymlMKJKK0NZT0V-MtNcVpzqi8JrHeX7JbFh2UOnJC494TTYrXACaBNrOhjUTyvWaZ8',
  );

  static bool get webPushConfigured => firebaseWebAppId != '' && firebaseVapidKey != '';
}
