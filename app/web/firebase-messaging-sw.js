// Shows RAEED OS notifications while the web app is closed (on iPhone: iOS 16.4+, opened
// from the Home Screen icon). The app registers this worker when notifications are turned on.
importScripts("firebase-config.js");

// Opens (or brings back) the app when a notification is tapped. Registered before Firebase
// so it runs even when the message has no link.
self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  event.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true }).then((list) => {
      for (const client of list) {
        if ("focus" in client) return client.focus();
      }
      return clients.openWindow("/");
    }),
  );
});

if (self.RAEED_FIREBASE && self.RAEED_FIREBASE.appId) {
  importScripts("https://www.gstatic.com/firebasejs/12.19.0/firebase-app-compat.js");
  importScripts("https://www.gstatic.com/firebasejs/12.19.0/firebase-messaging-compat.js");
  firebase.initializeApp(self.RAEED_FIREBASE);
  // Messages with a title and body are shown by Firebase itself.
  firebase.messaging();
}
