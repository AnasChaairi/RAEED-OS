import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:image_picker/image_picker.dart';

import '../notifications/inbox.dart';
import '../setup/setup_repository.dart';
import '../setup/widgets.dart';
import '../theme/raeed_theme.dart';
import '../widgets/form_error.dart';
import 'articles.dart';

/// Replaced in tests.
@visibleForTesting
Future<Uint8List?> Function() pickArticleImage = () async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
  return file?.readAsBytes();
};

String _date(DateTime? t) => t == null ? '' : notificationTime(t);

// Pictures ----------------------------------------------------------------------------------------

/// A picture of a مقال: from this phone if it was just picked, otherwise through a signed link.
class ArticleImage extends StatefulWidget {
  const ArticleImage({super.key, required this.path, this.fit = BoxFit.cover, this.aspectRatio});

  final String path;
  final BoxFit fit;

  /// Null: the picture's own shape.
  final double? aspectRatio;

  @override
  State<ArticleImage> createState() => _ArticleImageState();
}

class _ArticleImageState extends State<ArticleImage> {
  Future<String?>? _url;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ArticleImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      _url = null;
      _resolve();
    }
  }

  void _resolve() {
    final store = ArticlesScope.read(context);
    if (_url == null && store != null && store.localImage(widget.path) == null) _url = store.imageUrl(widget.path);
  }

  Widget _placeholder({bool broken = false}) => AspectRatio(
        aspectRatio: widget.aspectRatio ?? 16 / 9,
        child: ColoredBox(
          color: RaeedColors.surfaceAlt,
          child: Center(
            child: broken
                ? const Icon(Icons.broken_image_outlined, color: RaeedColors.grey)
                : const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        ),
      );

  Widget _sized(Widget image) =>
      widget.aspectRatio == null ? image : AspectRatio(aspectRatio: widget.aspectRatio!, child: image);

  @override
  Widget build(BuildContext context) {
    final local = ArticlesScope.read(context)?.localImage(widget.path);
    if (local != null) return _sized(Image.memory(local, fit: widget.fit, width: double.infinity));
    return FutureBuilder<String?>(
      future: _url,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return _placeholder();
        final url = snap.data;
        if (url == null) return _placeholder(broken: true);
        return _sized(Image.network(
          url,
          fit: widget.fit,
          width: double.infinity,
          loadingBuilder: (context, child, progress) => progress == null ? child : _placeholder(),
          errorBuilder: (_, _, _) => _placeholder(broken: true),
        ));
      },
    );
  }
}

/// Shows the pictures inside the text. In the editor each has a button to remove it.
class _ImageEmbedBuilder extends EmbedBuilder {
  const _ImageEmbedBuilder();

  @override
  String get key => BlockEmbed.imageType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final path = embedContext.node.value.data as String;
    final image = ClipRRect(borderRadius: BorderRadius.circular(12), child: ArticleImage(path: path, fit: BoxFit.fitWidth));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: embedContext.readOnly
          ? image
          : Stack(
              children: [
                image,
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: IconButton.filledTonal(
                    tooltip: 'حذف الصورة',
                    onPressed: () {
                      final offset = embedContext.node.documentOffset;
                      embedContext.controller.replaceText(offset, 1, '', TextSelection.collapsed(offset: offset));
                    },
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
              ],
            ),
    );
  }
}

DefaultStyles _readingStyles(BuildContext context) {
  final base = DefaultStyles.getInstance(context);
  final body = Theme.of(context).textTheme.bodyLarge!.copyWith(fontSize: 16.5, height: 1.9, color: RaeedColors.ink);
  TextStyle heading(double size) =>
      body.copyWith(fontSize: size, height: 1.5, fontWeight: FontWeight.w700, color: RaeedColors.blue);
  return base.merge(DefaultStyles(
    paragraph: DefaultTextBlockStyle(body, HorizontalSpacing.zero, const VerticalSpacing(4, 4), VerticalSpacing.zero, null),
    h1: DefaultTextBlockStyle(heading(22), HorizontalSpacing.zero, const VerticalSpacing(16, 6), VerticalSpacing.zero, null),
    h2: DefaultTextBlockStyle(heading(19), HorizontalSpacing.zero, const VerticalSpacing(14, 4), VerticalSpacing.zero, null),
    h3: DefaultTextBlockStyle(heading(17), HorizontalSpacing.zero, const VerticalSpacing(12, 4), VerticalSpacing.zero, null),
    quote: DefaultTextBlockStyle(
      body.copyWith(fontWeight: FontWeight.w500, color: const Color(0xFF3730A3)),
      const HorizontalSpacing(14, 14),
      const VerticalSpacing(10, 10),
      const VerticalSpacing(2, 2),
      BoxDecoration(
        color: const Color(0xFFF5F3FF),
        borderRadius: BorderRadius.circular(10),
      ),
    ),
  ));
}

// Cards and lists -------------------------------------------------------------------------------

class ArticleCard extends StatelessWidget {
  const ArticleCard({super.key, required this.article, required this.onTap, this.fresh = false, this.forAuthor = false});

  final Article article;
  final VoidCallback onTap;
  final bool fresh;

  /// The مشرف العام: draft or published, and how many parents were told.
  final bool forAuthor;

  @override
  Widget build(BuildContext context) {
    final a = article;
    final text = Theme.of(context).textTheme;
    return Material(
      key: Key('article-${a.id}'),
      color: fresh ? RaeedColors.starSoft : RaeedColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: fresh ? RaeedColors.starStart : RaeedColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (a.coverPath != null) ArticleImage(path: a.coverPath!, aspectRatio: 16 / 9),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(a.title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      if (fresh) const _Pill(text: 'جديد', color: RaeedColors.error),
                      if (forAuthor)
                        _Pill(
                          text: a.published ? 'منشور' : 'مسودة',
                          color: a.published ? RaeedColors.blue : RaeedColors.grey,
                        ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [_date(a.shownDate), if (a.authorName != null) a.authorName!].join(' · '),
                    style: text.bodySmall?.copyWith(color: RaeedColors.grey),
                  ),
                  if (a.excerpt.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(a.excerpt, maxLines: 3, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
                  ],
                  if (forAuthor && a.notified) ...[
                    const SizedBox(height: 6),
                    Text('أُرسل إشعار إلى ${a.recipients} من أولياء الأمور',
                        style: text.bodySmall?.copyWith(color: RaeedColors.blue)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(start: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.white)),
      );
}

/// The list of مقالات: published ones for parents; all of them, with a button for a new
/// one, for the مشرف العام ([forAuthor]).
class ArticlesList extends StatelessWidget {
  const ArticlesList({super.key, this.forAuthor = false});

  final bool forAuthor;

  @override
  Widget build(BuildContext context) {
    final store = ArticlesScope.of(context);
    if (store == null) return const SizedBox.shrink();
    if (!store.loaded) WidgetsBinding.instance.addPostFrameCallback((_) => store.load());
    final inbox = InboxScope.of(context);
    final freshIds = {for (final n in inbox?.unreadArticles ?? const <AppNotification>[]) n.articleId};
    final list = forAuthor ? store.items : store.published;
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () async {
        await store.load();
        await inbox?.load();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          if (forAuthor) ...[
            FilledButton.icon(
              key: const Key('new-article'),
              onPressed: () => openArticleEditor(context),
              icon: const Icon(Icons.edit_note),
              label: const Text('تربوية جديدة'),
            ),
            const SizedBox(height: 16),
          ],
          if (list.isEmpty) ...[
            const SizedBox(height: 80),
            Icon(Icons.article_outlined, size: 56, color: RaeedColors.grey.withValues(alpha: 0.6)),
            const SizedBox(height: 12),
            Text(
              !store.loaded
                  ? 'جارٍ التحميل…'
                  : store.failed
                      ? 'تعذّر تحميل التربويات. اسحب للأسفل للمحاولة مجدداً.'
                      : forAuthor
                          ? 'لم تكتب أي تربوية بعد.'
                          : 'لا توجد تربويات بعد.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: RaeedColors.grey),
            ),
          ],
          for (final a in list) ...[
            ArticleCard(
              article: a,
              fresh: freshIds.contains(a.id),
              forAuthor: forAuthor,
              onTap: () => forAuthor ? openArticleEditor(context, article: a) : openArticle(context, a),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

/// The مشرف العام's page for the مقالات.
class ArticlesScreen extends StatelessWidget {
  const ArticlesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('التربويات')),
        body: const ArticlesList(forAuthor: true),
      );
}

/// On the مشرف العام's dashboard: the latest article and the button for a new one.
class ArticlesDashboardCard extends StatelessWidget {
  const ArticlesDashboardCard({super.key});

  @override
  Widget build(BuildContext context) {
    final store = ArticlesScope.of(context);
    if (store == null) return const SizedBox.shrink();
    if (!store.loaded) WidgetsBinding.instance.addPostFrameCallback((_) => store.load());
    final latest = store.items.isEmpty ? null : store.items.first;
    final drafts = store.items.where((a) => !a.published).length;
    final text = Theme.of(context).textTheme;
    return Card(
      key: const Key('articles-card'),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push<void>(context, MaterialPageRoute(builder: (_) => const ArticlesScreen())),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: const BoxDecoration(gradient: RaeedColors.sky, shape: BoxShape.circle),
                    child: const Icon(Icons.article, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('التربويات', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        Text(
                          latest == null
                              ? 'اكتب تربويات بالصور لأولياء الأمور.'
                              : [
                                  'آخر تربوية: ${latest.title}',
                                  if (drafts > 0) '$drafts ${drafts == 1 ? 'مسودة' : 'مسودات'}',
                                ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: RaeedColors.grey),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left, color: RaeedColors.grey),
                ],
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                key: const Key('dashboard-new-article'),
                onPressed: () => openArticleEditor(context),
                icon: const Icon(Icons.edit_note),
                label: const Text('تربوية جديدة'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// Reading ---------------------------------------------------------------------------------------

/// Opens [a] to read and marks its notification read.
Future<void> openArticle(BuildContext context, Article a) {
  InboxScope.read(context)?.markArticleRead(a.id);
  return Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ArticleScreen(article: a)));
}

/// One تربوية, as parents read it: the cover across the top, then the text on a rounded
/// sheet. [preview]: the مشرف العام checks it before publishing.
class ArticleScreen extends StatefulWidget {
  const ArticleScreen({super.key, required this.article, this.preview = false});

  final Article article;
  final bool preview;

  @override
  State<ArticleScreen> createState() => _ArticleScreenState();
}

class _ArticleScreenState extends State<ArticleScreen> {
  late final QuillController _controller = QuillController(
    document: _document(widget.article.content),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.article;
    final text = Theme.of(context).textTheme;
    final cover = a.coverPath;
    final sheet = Container(
      color: RaeedColors.surface,
      padding: EdgeInsets.fromLTRB(22, cover == null ? 16 : 0, 22, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.preview)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: RaeedColors.starSoft, borderRadius: BorderRadius.circular(12)),
              child: const Text('هكذا ستظهر لأولياء الأمور.'),
            ),
          const TarbawiyatTag(),
          const SizedBox(height: 10),
          Text(a.title, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.45)),
          const SizedBox(height: 12),
          ReadingByline(
            name: a.authorName ?? 'المشرف العام',
            details: [if (!widget.preview) _date(a.shownDate), a.readingLabel].where((s) => s.isNotEmpty).join(' · '),
            color: RaeedColors.violetDeep,
          ),
          const Divider(height: 30),
          QuillEditor.basic(
            controller: _controller,
            config: QuillEditorConfig(
              scrollable: false,
              showCursor: false,
              customStyles: _readingStyles(context),
              embedBuilders: const [_ImageEmbedBuilder()],
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: RaeedColors.surface,
      body: CustomScrollView(
        key: const Key('article-reader'),
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: cover == null ? null : 270,
            backgroundColor: RaeedColors.surface,
            surfaceTintColor: Colors.transparent,
            // Over the cover the picture speaks for itself.
            title: cover == null ? Text(widget.preview ? 'معاينة' : 'تربويات') : null,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: IconButton.filledTonal(
                style: IconButton.styleFrom(backgroundColor: Colors.white.withValues(alpha: 0.9)),
                tooltip: 'رجوع',
                onPressed: () => Navigator.maybePop(context),
                icon: const BackButtonIcon(),
              ),
            ),
            flexibleSpace: cover == null
                ? null
                : FlexibleSpaceBar(
                    collapseMode: CollapseMode.parallax,
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        ArticleImage(path: cover),
                        // The text sheet's rounded top, over the bottom of the cover.
                        const Align(
                          alignment: Alignment.bottomCenter,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: RaeedColors.surface,
                              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                            ),
                            child: SizedBox(height: 26, width: double.infinity),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          SliverToBoxAdapter(child: sheet),
        ],
      ),
    );
  }
}

/// The violet «تربويات» label.
class TarbawiyatTag extends StatelessWidget {
  const TarbawiyatTag({super.key});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: RaeedColors.violetSoft, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.menu_book, size: 15, color: RaeedColors.violetDeep),
            const SizedBox(width: 6),
            Text('تربويات',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: RaeedColors.violetDeep,
                      fontWeight: FontWeight.w600,
                    )),
          ],
        ),
      );
}

/// Who wrote it, and when: a round initial, the name, then [details].
class ReadingByline extends StatelessWidget {
  const ReadingByline({super.key, required this.name, required this.details, required this.color});

  final String name;
  final String details;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: color,
          child: Text(name.characters.first, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name, style: text.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
              if (details.isNotEmpty) Text(details, style: text.bodySmall?.copyWith(color: RaeedColors.grey)),
            ],
          ),
        ),
      ],
    );
  }
}

Document _document(List<dynamic> ops) {
  if (ops.isEmpty) return Document();
  try {
    return Document.fromJson(ops);
  } catch (_) {
    return Document();
  }
}

/// The first lines of [doc] as plain text, for cards and the notification.
String articleExcerpt(Document doc) {
  final plain = doc.toPlainText().replaceAll('￼', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return plain.length <= 300 ? plain : '${plain.substring(0, 300)}…';
}

// Writing ---------------------------------------------------------------------------------------

Future<void> openArticleEditor(BuildContext context, {Article? article}) =>
    Navigator.push<void>(context, MaterialPageRoute(builder: (_) => ArticleEditorScreen(article: article)));

/// The مشرف العام writes or edits a مقال: cover, title and styled text with pictures.
class ArticleEditorScreen extends StatefulWidget {
  const ArticleEditorScreen({super.key, this.article});

  /// Null: a new one.
  final Article? article;

  @override
  State<ArticleEditorScreen> createState() => _ArticleEditorScreenState();
}

class _ArticleEditorScreenState extends State<ArticleEditorScreen> {
  late final String _id = widget.article?.id ?? newArticleId();
  late final TextEditingController _title = TextEditingController(text: widget.article?.title ?? '');
  late final QuillController _controller = QuillController(
    document: _document(widget.article?.content ?? const []),
    selection: const TextSelection.collapsed(offset: 0),
  );
  final _editorFocus = FocusNode();
  final _editorScroll = ScrollController();

  late String? _cover = widget.article?.coverPath;

  /// Pictures the saved version uses, and those uploaded since: whatever the text no
  /// longer uses is removed on save.
  late final Set<String> _savedImages = widget.article?.imagePaths ?? {};
  final Set<String> _uploaded = {};

  late bool _published = widget.article?.published ?? false;
  late bool _notified = widget.article?.notified ?? false;
  bool _saved = false;
  bool _dirty = false;
  bool _busy = false;
  bool _uploading = false;
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _saved = widget.article != null;
    _controller.document.changes.listen((_) => _markDirty());
    _title.addListener(_markDirty);
    _editorFocus.addListener(() => setState(() => _editing = _editorFocus.hasFocus));
  }

  void _markDirty() {
    if (!_dirty && mounted) setState(() => _dirty = true);
  }

  @override
  void dispose() {
    _title.dispose();
    _controller.dispose();
    _editorFocus.dispose();
    _editorScroll.dispose();
    super.dispose();
  }

  ArticlesStore get _store => ArticlesScope.read(context)!;

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<String?> _pickAndUpload() async {
    final bytes = await pickArticleImage();
    if (bytes == null || !mounted) return null;
    setState(() => _uploading = true);
    try {
      final path = await _store.uploadImage(_id, bytes);
      _uploaded.add(path);
      return path;
    } on SetupError catch (e) {
      if (mounted) _snack(setupFailureMessage(e.failure));
      return null;
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _pickCover() async {
    final path = await _pickAndUpload();
    if (path == null || !mounted) return;
    setState(() {
      _cover = path;
      _dirty = true;
    });
  }

  Future<void> _insertImage() async {
    final path = await _pickAndUpload();
    if (path == null || !mounted) return;
    final sel = _controller.selection;
    final index = sel.isValid ? sel.baseOffset : _controller.document.length - 1;
    final length = sel.isValid ? sel.extentOffset - sel.baseOffset : 0;
    _controller.replaceText(index, length, BlockEmbed.image(path), null);
    _controller.replaceText(index + 1, 0, '\n', TextSelection.collapsed(offset: index + 2));
  }

  Article _current() => Article(
        id: _id,
        title: _title.text.trim(),
        coverPath: _cover,
        content: _controller.document.toDelta().toJson(),
        excerpt: articleExcerpt(_controller.document),
        published: _published,
        notified: _notified,
        authorName: widget.article?.authorName,
      );

  String? _problem() {
    if (_title.text.trim().isEmpty) return 'اكتب العنوان.';
    final a = _current();
    if (a.excerpt.isEmpty && embeddedImages(a.content).isEmpty) return 'اكتب النص.';
    return null;
  }

  /// Saves; true when it worked.
  Future<bool> _save() async {
    final problem = _problem();
    if (problem != null) {
      _snack(problem);
      return false;
    }
    final a = _current();
    setState(() => _busy = true);
    try {
      await _store.save(a);
      final unused = {..._savedImages, ..._uploaded}.difference(a.imagePaths);
      await _store.removeImages(unused);
      _savedImages
        ..clear()
        ..addAll(a.imagePaths);
      _uploaded.clear();
      if (mounted) {
        setState(() {
          _saved = true;
          _dirty = false;
        });
      }
      return true;
    } on SetupError catch (e) {
      if (mounted) _snack(setupFailureMessage(e.failure));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveDraft() async {
    if (await _save() && mounted) _snack(_published ? 'حُفظت التعديلات.' : 'حُفظت كمسودة.');
  }

  Future<void> _publish() async {
    final problem = _problem();
    if (problem != null) return _snack(problem);
    var notify = !_notified;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, setDialog) => AlertDialog(
          title: const Text('نشر التربوية؟'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('تظهر لجميع أولياء الأمور في قسم «تربويات».'),
              if (!_notified)
                SwitchListTile(
                  key: const Key('article-notify'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إرسال إشعار لأولياء الأمور'),
                  value: notify,
                  onChanged: (v) => setDialog(() => notify = v),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('رجوع')),
            FilledButton(
              key: const Key('confirm-publish-article'),
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('نشر'),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    if (!await _save() || !mounted) return;
    setState(() => _busy = true);
    try {
      final n = await _store.publish(_id, notify: notify);
      if (!mounted) return;
      _published = true;
      if (notify) _notified = true;
      _snack(n > 0 ? 'نُشرت وأُرسل إشعار إلى $n من أولياء الأمور.' : 'نُشرت التربوية.');
      Navigator.pop(context);
    } on SetupError catch (e) {
      if (mounted) _snack(setupFailureMessage(e.failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unpublish() async {
    setState(() => _busy = true);
    try {
      await _store.unpublish(_id);
      if (!mounted) return;
      setState(() => _published = false);
      _snack('أُلغي النشر: أصبحت مسودة لا يراها أولياء الأمور.');
    } on SetupError catch (e) {
      if (mounted) _snack(setupFailureMessage(e.failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('حذف هذه التربوية؟'),
        content: const Text('تُحذف مع صورها، وتختفي عند أولياء الأمور ومن إشعاراتهم.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('إلغاء')),
          TextButton(
            key: const Key('confirm-delete-article'),
            style: TextButton.styleFrom(foregroundColor: RaeedColors.error),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (_saved) {
        await _store.delete(_id);
      } else {
        await _store.removeImages(_uploaded);
      }
      if (mounted) Navigator.pop(context);
    } on SetupError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      _snack(setupFailureMessage(e.failure));
    }
  }

  void _preview() => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => ArticleScreen(article: _current(), preview: true)),
      );

  /// Leaving with changes not saved: keep editing, or drop them.
  Future<void> _confirmLeave() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('الخروج دون حفظ؟'),
        content: const Text('ستضيع التغييرات التي لم تُحفظ.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const Text('متابعة الكتابة')),
          TextButton(
            key: const Key('discard-article'),
            style: TextButton.styleFrom(foregroundColor: RaeedColors.error),
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('خروج'),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    await _store.removeImages(_uploaded);
    _dirty = false;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.article == null ? 'تربوية جديدة' : 'تعديل التربوية'),
          actions: [
            IconButton(
              key: const Key('preview-article'),
              tooltip: 'معاينة',
              onPressed: _busy ? null : _preview,
              icon: const Icon(Icons.visibility_outlined),
            ),
            PopupMenuButton<String>(
              key: const Key('article-menu'),
              enabled: !_busy,
              onSelected: (v) => switch (v) {
                'unpublish' => _unpublish(),
                _ => _delete(),
              },
              itemBuilder: (_) => [
                if (_published) const PopupMenuItem(value: 'unpublish', child: Text('إلغاء النشر')),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('حذف التربوية', style: TextStyle(color: RaeedColors.error)),
                ),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            // While typing the text with the keyboard open, the title and cover fold into a
            // slim bar so the text has room; tapping the bar (or closing the keyboard)
            // brings them back.
            AnimatedSize(
              duration: const Duration(milliseconds: 180),
              child: _editing && MediaQuery.viewInsetsOf(context).bottom > 0
                  ? _CollapsedHeader(
                      title: _title.text.trim(),
                      cover: _cover,
                      onExpand: _editorFocus.unfocus,
                    )
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CoverPicker(
                            path: _cover,
                            uploading: _uploading,
                            onPick: _busy ? null : _pickCover,
                            onRemove: () => setState(() {
                              _cover = null;
                              _dirty = true;
                            }),
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            key: const Key('article-title'),
                            controller: _title,
                            maxLength: 200,
                            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                            decoration: const InputDecoration(hintText: 'العنوان', counterText: ''),
                          ),
                        ],
                      ),
                    ),
            ),
            if (_uploading) const LinearProgressIndicator(minHeight: 2),
            Container(
              decoration: const BoxDecoration(
                color: RaeedColors.surface,
                border: Border.symmetric(horizontal: BorderSide(color: RaeedColors.line)),
              ),
              child: Row(
                children: [
                  // First, so it is always in view: the rest of the toolbar scrolls.
                  IconButton(
                    key: const Key('insert-article-image'),
                    tooltip: 'إدراج صورة',
                    color: RaeedColors.blue,
                    onPressed: _uploading || _busy ? null : _insertImage,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                  ),
                  const SizedBox(height: 28, child: VerticalDivider(width: 1)),
                  Expanded(
                    child: QuillSimpleToolbar(
                      controller: _controller,
                      config: const QuillSimpleToolbarConfig(
                        multiRowsDisplay: false,
                        showFontFamily: false,
                        showSmallButton: false,
                        showInlineCode: false,
                        showCodeBlock: false,
                        showListCheck: false,
                        showSearchButton: false,
                        showSubscript: false,
                        showSuperscript: false,
                        showIndent: false,
                        showStrikeThrough: false,
                        showAlignmentButtons: true,
                        showJustifyAlignment: false,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: QuillEditor(
                key: const Key('article-body'),
                controller: _controller,
                focusNode: _editorFocus,
                scrollController: _editorScroll,
                config: QuillEditorConfig(
                  placeholder: 'اكتب النص هنا…',
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                  customStyles: _readingStyles(context),
                  embedBuilders: const [_ImageEmbedBuilder()],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                decoration: const BoxDecoration(
                  color: RaeedColors.surface,
                  border: Border(top: BorderSide(color: RaeedColors.line)),
                ),
                child: _published
                    ? FilledButton.icon(
                        key: const Key('save-article'),
                        onPressed: _busy || _uploading ? null : _saveDraft,
                        icon: _busy ? const ButtonSpinner() : const Icon(Icons.save_outlined),
                        label: const Text('حفظ التعديلات'),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              key: const Key('save-article'),
                              onPressed: _busy || _uploading ? null : _saveDraft,
                              icon: const Icon(Icons.save_outlined),
                              label: const Text('حفظ كمسودة'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.icon(
                              key: const Key('publish-article'),
                              onPressed: _busy || _uploading ? null : _publish,
                              icon: _busy ? const ButtonSpinner() : const Icon(Icons.send),
                              label: const Text('نشر'),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CoverPicker extends StatelessWidget {
  const _CoverPicker({required this.path, required this.uploading, required this.onPick, required this.onRemove});

  final String? path;
  final bool uploading;
  final VoidCallback? onPick;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    if (path == null) {
      return OutlinedButton.icon(
        key: const Key('article-cover'),
        onPressed: uploading ? null : onPick,
        icon: const Icon(Icons.image_outlined),
        label: const Text('إضافة صورة الغلاف'),
      );
    }
    return SizedBox(
      height: 120,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(12), child: ArticleImage(path: path!)),
          PositionedDirectional(
            top: 6,
            end: 6,
            child: Row(
              children: [
                IconButton.filledTonal(
                  key: const Key('change-article-cover'),
                  tooltip: 'تغيير الغلاف',
                  onPressed: uploading ? null : onPick,
                  icon: const Icon(Icons.edit, size: 18),
                ),
                IconButton.filledTonal(
                  key: const Key('remove-article-cover'),
                  tooltip: 'إزالة الغلاف',
                  onPressed: onRemove,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The title and cover, folded while the text is being typed. Tapping opens them again.
class _CollapsedHeader extends StatelessWidget {
  const _CollapsedHeader({required this.title, required this.cover, required this.onExpand});

  final String title;
  final String? cover;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      key: const Key('article-header-collapsed'),
      color: RaeedColors.surfaceAlt,
      child: InkWell(
        onTap: onExpand,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: cover == null
                      ? const ColoredBox(
                          color: RaeedColors.surface,
                          child: Icon(Icons.image_outlined, size: 20, color: RaeedColors.grey),
                        )
                      : ArticleImage(path: cover!),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title.isEmpty ? 'بدون عنوان' : title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: title.isEmpty ? RaeedColors.grey : RaeedColors.ink,
                  ),
                ),
              ),
              const Icon(Icons.edit_outlined, size: 18, color: RaeedColors.blue),
              const SizedBox(width: 4),
              Text('العنوان والغلاف', style: text.labelMedium?.copyWith(color: RaeedColors.blue)),
            ],
          ),
        ),
      ),
    );
  }
}
