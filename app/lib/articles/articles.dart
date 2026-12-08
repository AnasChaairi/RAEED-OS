import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../setup/setup_repository.dart';

/// The private storage bucket for the pictures of مقالات, one folder per article.
const articleImagesBucket = 'article-images';

/// A مقال: a blog-style article written by a مشرف عام for أولياء الأمور.
class Article {
  const Article({
    required this.id,
    required this.title,
    required this.content,
    this.coverPath,
    this.excerpt = '',
    this.published = false,
    this.notified = false,
    this.recipients = 0,
    this.authorName,
    this.createdAt,
    this.updatedAt,
    this.publishedAt,
  });

  factory Article.fromRow(Map<String, dynamic> r) => Article(
        id: r['id'] as String,
        title: r['title'] as String,
        coverPath: r['cover_path'] as String?,
        content: List<dynamic>.of(r['content'] as List? ?? const []),
        excerpt: r['excerpt'] as String? ?? '',
        published: r['status'] == 'published',
        notified: r['notified_at'] != null,
        recipients: (r['recipients'] as num?)?.toInt() ?? 0,
        authorName: (r['author'] as Map?)?['full_name'] as String?,
        createdAt: _date(r['created_at']),
        updatedAt: _date(r['updated_at']),
        publishedAt: _date(r['published_at']),
      );

  static DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

  final String id;
  final String title;

  /// A file in [articleImagesBucket], shown above the title and on the cards.
  final String? coverPath;

  /// The text as a Quill Delta: a list of insert operations with their styles.
  final List<dynamic> content;

  /// The first lines as plain text.
  final String excerpt;
  final bool published;

  /// Parents were told about it.
  final bool notified;

  /// How many parents were notified.
  final int recipients;
  final String? authorName;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? publishedAt;

  /// When parents see it was written.
  DateTime? get shownDate => publishedAt ?? updatedAt ?? createdAt;

  /// About how long it takes to read, in minutes (180 words a minute, at least 1).
  int get readingMinutes {
    var words = 0;
    for (final op in content) {
      final insert = op is Map ? op['insert'] : null;
      if (insert is String) words += insert.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
    }
    return max(1, (words / 180).ceil());
  }

  /// «5 دقائق قراءة».
  String get readingLabel {
    final n = readingMinutes;
    return switch (n) {
      1 => 'دقيقة قراءة',
      2 => 'دقيقتان قراءة',
      <= 10 => '$n دقائق قراءة',
      _ => '$n دقيقة قراءة',
    };
  }

  /// Every picture it uses: the cover and those in the text.
  Set<String> get imagePaths => {?coverPath, ...embeddedImages(content)};
}

/// The pictures inside a Quill Delta.
Set<String> embeddedImages(List<dynamic> ops) => {
      for (final op in ops)
        if (op is Map && op['insert'] is Map && (op['insert'] as Map)['image'] is String)
          (op['insert'] as Map)['image'] as String,
    };

/// A random id for a new article, so its pictures can be uploaded before it is first saved.
String newArticleId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Every call throws [SetupError].
abstract interface class ArticlesRepository {
  /// Newest first. Parents get the published ones only.
  Future<List<Article>> load();

  /// Creates or updates [a]: title, cover, content and excerpt. Never its status.
  Future<void> save(Article a);

  /// Publishes [id]. With [notify], parents not yet told get a notification.
  /// Returns how many were notified now.
  Future<int> publish(String id, {required bool notify});

  /// Back to draft: parents no longer see it.
  Future<void> unpublish(String id);

  /// Deletes it, its pictures and its notifications.
  Future<void> delete(String id);

  /// Stores a picture for article [articleId] and returns its path.
  Future<String> uploadImage(String articleId, Uint8List bytes);

  /// Best effort: pictures no longer used.
  Future<void> removeImages(Iterable<String> paths);

  /// Links that show [paths] for about an hour.
  Future<Map<String, String>> signedUrls(Iterable<String> paths);
}

class SupabaseArticlesRepository implements ArticlesRepository {
  SupabaseArticlesRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<List<Article>> load() => guardSupabase(() async {
        final rows = await _db
            .from('articles')
            .select('id, title, cover_path, content, excerpt, status, created_at, updated_at, published_at, '
                'notified_at, recipients, author:people!articles_author_id_fkey(full_name)')
            .order('created_at', ascending: false)
            .limit(200);
        final list = [for (final r in rows) Article.fromRow(r)];
        list.sort((a, b) => (b.shownDate ?? DateTime(0)).compareTo(a.shownDate ?? DateTime(0)));
        return list;
      });

  @override
  Future<void> save(Article a) => guardSupabase(() => _db.from('articles').upsert({
        'id': a.id,
        'title': a.title,
        'cover_path': a.coverPath,
        'content': a.content,
        'excerpt': a.excerpt,
      }));

  @override
  Future<int> publish(String id, {required bool notify}) => guardSupabase(() async {
        final n = await _db.rpc<dynamic>('publish_article', params: {'p_id': id, 'p_notify': notify});
        return (n as num?)?.toInt() ?? 0;
      });

  @override
  Future<void> unpublish(String id) =>
      guardSupabase(() => _db.from('articles').update({'status': 'draft'}).eq('id', id));

  @override
  Future<void> delete(String id) => guardSupabase(() async {
        final bucket = _db.storage.from(articleImagesBucket);
        try {
          final files = await bucket.list(path: id);
          if (files.isNotEmpty) await bucket.remove([for (final f in files) '$id/${f.name}']);
        } catch (_) {
          // Leftover pictures cost a few hundred kilobytes; nobody can see them any more.
        }
        await _db.rpc<void>('delete_article', params: {'p_id': id});
      });

  @override
  Future<String> uploadImage(String articleId, Uint8List bytes) => guardSupabase(() async {
        final (ext, type) = imageType(bytes);
        final path = '$articleId/${DateTime.now().millisecondsSinceEpoch}.$ext';
        await _db.storage
            .from(articleImagesBucket)
            .uploadBinary(path, bytes, fileOptions: FileOptions(contentType: type));
        return path;
      });

  @override
  Future<void> removeImages(Iterable<String> paths) async {
    if (paths.isEmpty) return;
    try {
      await _db.storage.from(articleImagesBucket).remove(paths.toList());
    } catch (_) {
      // Best effort.
    }
  }

  @override
  Future<Map<String, String>> signedUrls(Iterable<String> paths) => guardSupabase(() async {
        if (paths.isEmpty) return const {};
        final signed = await _db.storage.from(articleImagesBucket).createSignedUrlsResult(paths.toList(), 3600);
        return {for (final s in signed) if (s is SignedUrlSuccess) s.path: s.signedUrl};
      });
}

/// The file extension and type of a JPEG, PNG or WebP picture.
(String, String) imageType(Uint8List b) {
  if (b.length > 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return ('png', 'image/png');
  if (b.length > 12 && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP') return ('webp', 'image/webp');
  return ('jpg', 'image/jpeg');
}

/// The مقالات and the links to their pictures.
class ArticlesStore extends ChangeNotifier {
  ArticlesStore(this._repo);

  final ArticlesRepository _repo;
  List<Article> _items = const [];
  bool _loaded = false;
  bool _failed = false;
  bool _loading = false;

  /// Pictures picked on this phone, shown without a download.
  final Map<String, Uint8List> _local = {};
  final Map<String, (String, DateTime)> _urls = {};

  ArticlesRepository get repo => _repo;
  List<Article> get items => _items;
  List<Article> get published => [for (final a in _items) if (a.published) a];
  bool get loaded => _loaded;
  bool get failed => _failed;

  Article? byId(String? id) {
    for (final a in _items) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Fetches the list. Keeps the last one when offline.
  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    try {
      _items = await _repo.load();
      _failed = false;
    } catch (_) {
      _failed = true;
    } finally {
      _loading = false;
      _loaded = true;
      notifyListeners();
    }
  }

  /// Fetches the list again if it was shown before.
  Future<void> refresh() async {
    if (_loaded) await load();
  }

  /// Throws [SetupError].
  Future<void> save(Article a) async {
    await _repo.save(a);
    await load();
  }

  /// Throws [SetupError]. Returns how many parents were notified.
  Future<int> publish(String id, {required bool notify}) async {
    final n = await _repo.publish(id, notify: notify);
    await load();
    return n;
  }

  /// Throws [SetupError].
  Future<void> unpublish(String id) async {
    await _repo.unpublish(id);
    await load();
  }

  /// Throws [SetupError].
  Future<void> delete(String id) async {
    await _repo.delete(id);
    _items = [for (final a in _items) if (a.id != id) a];
    notifyListeners();
  }

  /// Throws [SetupError].
  Future<String> uploadImage(String articleId, Uint8List bytes) async {
    final path = await _repo.uploadImage(articleId, bytes);
    _local[path] = bytes;
    return path;
  }

  Future<void> removeImages(Iterable<String> paths) => _repo.removeImages(paths);

  /// The bytes of a picture picked on this phone, if it was.
  Uint8List? localImage(String path) => _local[path];

  /// A link that shows [path], or null when offline.
  Future<String?> imageUrl(String path) async {
    final cached = _urls[path];
    if (cached != null && cached.$2.isAfter(DateTime.now())) return cached.$1;
    try {
      final urls = await _repo.signedUrls([path]);
      final url = urls[path] ?? urls.values.firstOrNull;
      if (url == null) return null;
      _urls[path] = (url, DateTime.now().add(const Duration(minutes: 50)));
      return url;
    } catch (_) {
      return null;
    }
  }

  /// Someone else signs in on this phone.
  void clear() {
    _items = const [];
    _loaded = false;
    _local.clear();
    _urls.clear();
    notifyListeners();
  }
}

class ArticlesScope extends InheritedNotifier<ArticlesStore> {
  const ArticlesScope({super.key, required ArticlesStore? store, required super.child}) : super(notifier: store);

  /// Null where the app was started without one (tests that do not cover articles).
  static ArticlesStore? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArticlesScope>()?.notifier;

  static ArticlesStore? read(BuildContext context) => context.getInheritedWidgetOfExactType<ArticlesScope>()?.notifier;
}
