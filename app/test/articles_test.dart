import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart' show FlutterQuillLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:raeed_os/articles/article_screens.dart';
import 'package:raeed_os/articles/articles.dart';
import 'package:raeed_os/articles/parent_news.dart';
import 'package:raeed_os/notifications/inbox.dart';
import 'package:raeed_os/roles/app_role.dart';

import 'notifications_test.dart' show FakeNotificationsRepository;

/// A 1×1 PNG.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');

class FakeArticlesRepository implements ArticlesRepository {
  final items = <String, Article>{};
  final publishes = <({String id, bool notify})>[];
  final removed = <String>[];
  int uploads = 0;

  @override
  Future<List<Article>> load() async => items.values.toList().reversed.toList();

  @override
  Future<void> save(Article a) async {
    final old = items[a.id];
    items[a.id] = Article(
      id: a.id,
      title: a.title,
      coverPath: a.coverPath,
      content: a.content,
      excerpt: a.excerpt,
      published: old?.published ?? false,
      notified: old?.notified ?? false,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<int> publish(String id, {required bool notify}) async {
    publishes.add((id: id, notify: notify));
    final a = items[id]!;
    items[id] = Article(
      id: id,
      title: a.title,
      coverPath: a.coverPath,
      content: a.content,
      excerpt: a.excerpt,
      published: true,
      notified: a.notified || notify,
      recipients: notify ? 12 : 0,
      publishedAt: DateTime.now(),
    );
    return notify ? 12 : 0;
  }

  @override
  Future<void> unpublish(String id) async {}

  @override
  Future<void> delete(String id) async => items.remove(id);

  @override
  Future<String> uploadImage(String articleId, Uint8List bytes) async => '$articleId/${uploads++}.png';

  @override
  Future<void> removeImages(Iterable<String> paths) async => removed.addAll(paths);

  @override
  Future<Map<String, String>> signedUrls(Iterable<String> paths) async => const {};
}

Widget _app({required ArticlesStore articles, InboxStore? inbox, required Widget home}) => InboxScope(
      store: inbox,
      child: ArticlesScope(
        store: articles,
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, FlutterQuillLocalizations.delegate],
          home: home,
        ),
      ),
    );

void main() {
  setUp(() => pickArticleImage = () async => _png);

  testWidgets('the مشرف العام writes an article with a picture and publishes it with a notification',
      (tester) async {
    final repo = FakeArticlesRepository();
    final store = ArticlesStore(repo);
    await tester.pumpWidget(_app(articles: store, home: const ArticlesScreen()));
    await tester.pumpAndSettle();
    expect(find.text('لم تكتب أي تربوية بعد.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('new-article')));
    await tester.pumpAndSettle();

    // Nothing written yet: publishing explains what is missing.
    await tester.tap(find.byKey(const Key('publish-article')));
    await tester.pumpAndSettle();
    expect(find.text('اكتب العنوان.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('article-title')), 'أهمية القراءة');
    await tester.tap(find.byKey(const Key('article-cover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('insert-article-image')));
    await tester.pumpAndSettle();
    expect(repo.uploads, 2);

    await tester.tap(find.byKey(const Key('publish-article')));
    await tester.pumpAndSettle();
    expect(find.text('إرسال إشعار لأولياء الأمور'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-publish-article')));
    await tester.pumpAndSettle();

    expect(repo.publishes.single.notify, isTrue);
    final saved = repo.items.values.single;
    expect(saved.title, 'أهمية القراءة');
    expect(saved.coverPath, isNotNull);
    expect(embeddedImages(saved.content), hasLength(1));
    expect(repo.removed, isEmpty);
    // Back on the list, marked published.
    expect(find.text('أهمية القراءة'), findsOneWidget);
    expect(find.text('منشور'), findsOneWidget);
    expect(find.text('أُرسل إشعار إلى 12 من أولياء الأمور'), findsOneWidget);
  });

  testWidgets('a draft stays hidden from parents; a picture removed before saving is deleted', (tester) async {
    final repo = FakeArticlesRepository();
    final store = ArticlesStore(repo);
    await tester.pumpWidget(_app(articles: store, home: const ArticlesScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-article')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('article-title')), 'مسودة');
    await tester.tap(find.byKey(const Key('article-cover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remove-article-cover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('insert-article-image')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-article')));
    await tester.pumpAndSettle();

    expect(repo.publishes, isEmpty);
    expect(repo.removed, ['${repo.items.keys.single}/0.png']);
    expect(store.items.single.published, isFalse);
    expect(store.published, isEmpty);
  });

  testWidgets('parents see new تربويات under المستجدات › تربويات and read them', (tester) async {
    final repo = FakeArticlesRepository()
      ..items['a1'] = const Article(
        id: 'a1',
        title: 'نصائح للعطلة',
        content: [
          {'insert': 'عنوان فرعي'},
          {'insert': '\n', 'attributes': {'header': 2}},
          {'insert': 'نص ', 'attributes': {'bold': true}},
          {'insert': 'المقال الكامل\n'},
        ],
        excerpt: 'عنوان فرعي نص المقال الكامل',
        published: true,
        authorName: 'المشرف',
      )
      ..items['d1'] = const Article(id: 'd1', title: 'مسودة سرية', content: [{'insert': 'x\n'}]);
    final store = ArticlesStore(repo);
    final notifications = FakeNotificationsRepository()
      ..items.add(AppNotification(
        id: 'n1',
        kind: 'article',
        title: 'تربوية جديدة: نصائح للعطلة',
        body: '',
        createdAt: DateTime.now(),
        articleId: 'a1',
      ));
    final inbox = InboxStore(notifications);
    await inbox.load();
    expect(inbox.unreadArticles, hasLength(1));
    expect(AppNotification(id: 'x', kind: 'article', title: '', body: '', createdAt: DateTime.now()).tabFor(AppRole.parent), 3);

    await tester.pumpWidget(_app(articles: store, inbox: inbox, home: const Scaffold(body: ParentNewsTab())));
    await tester.pumpAndSettle();
    // The only new thing is an article: the tab opens on مقالات.
    expect(find.text('نصائح للعطلة'), findsOneWidget);
    expect(find.text('مسودة سرية'), findsNothing);
    expect(find.text('جديد'), findsOneWidget);

    await tester.tap(find.text('نصائح للعطلة'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-reader')), findsOneWidget);
    expect(find.textContaining('المقال الكامل', findRichText: true), findsOneWidget);
    expect(inbox.unreadArticles, isEmpty);

    // The bell keeps an article unread until it is opened.
    notifications.items.add(AppNotification(
        id: 'n2', kind: 'article', title: 't', body: '', createdAt: DateTime.now(), articleId: 'a2'));
    await inbox.load();
    await inbox.markAllRead(keepAnnouncements: true);
    expect(inbox.unreadArticles, hasLength(1));
  });

  testWidgets('while typing with the keyboard open, the title and cover fold into a bar that opens them again',
      (tester) async {
    final store = ArticlesStore(FakeArticlesRepository());
    await tester.pumpWidget(_app(articles: store, home: const ArticleEditorScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('article-title')), 'عنواني');

    await tester.tap(find.byKey(const Key('article-body')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-header-collapsed')), findsOneWidget);
    expect(find.byKey(const Key('article-title')), findsNothing);
    expect(find.text('عنواني'), findsOneWidget);

    await tester.tap(find.byKey(const Key('article-header-collapsed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-title')), findsOneWidget);
    expect(find.byKey(const Key('article-cover')), findsOneWidget);

    // Closing the keyboard also brings them back.
    await tester.tap(find.byKey(const Key('article-body')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-header-collapsed')), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('article-title')), findsOneWidget);
  });
}
