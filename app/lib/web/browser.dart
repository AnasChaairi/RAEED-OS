/// What the app needs from the browser when it runs as a web app (the iPhone Home Screen
/// version). On Android and iPhone builds every answer is "not a browser".
library;

export 'browser_stub.dart' if (dart.library.js_interop) 'browser_web.dart';
