import 'package:flutter/material.dart';

import '../notifications/announcements.dart';
import '../notifications/inbox.dart';
import '../theme/raeed_theme.dart';
import 'article_screens.dart';
import 'articles.dart';

/// The parent's «المستجدات» tab: a two-button switch between الإخبارات and التربويات,
/// each with its unread count.
class ParentNewsTab extends StatefulWidget {
  const ParentNewsTab({super.key});

  @override
  State<ParentNewsTab> createState() => _ParentNewsTabState();
}

class _ParentNewsTabState extends State<ParentNewsTab> {
  int? _index;

  @override
  Widget build(BuildContext context) {
    final inbox = InboxScope.of(context);
    final news = inbox?.unreadAnnouncements.length ?? 0;
    final articles = inbox?.unreadArticles.length ?? 0;
    // Until the parent picks: open on التربويات when only an article is new.
    final index = _index ?? (articles > 0 && news == 0 ? 1 : 0);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: RaeedColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: RaeedColors.line),
            ),
            child: Row(
              children: [
                _SwitchButton(
                  key: const Key('subtab-news'),
                  label: 'إخبارات',
                  icon: Icons.campaign,
                  count: news,
                  selected: index == 0,
                  gradient: const LinearGradient(colors: [RaeedColors.skyStart, RaeedColors.blue]),
                  onTap: () => setState(() => _index = 0),
                ),
                _SwitchButton(
                  key: const Key('subtab-articles'),
                  label: 'تربويات',
                  icon: Icons.menu_book,
                  count: articles,
                  selected: index == 1,
                  gradient: RaeedColors.violetGradient,
                  onTap: () => setState(() => _index = 1),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: IndexedStack(
            index: index,
            children: const [AnnouncementsList(), ParentArticlesFeed()],
          ),
        ),
      ],
    );
  }
}

class _SwitchButton extends StatelessWidget {
  const _SwitchButton({
    super.key,
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.gradient,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int count;
  final bool selected;
  final Gradient gradient;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : RaeedColors.grey;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              gradient: selected ? gradient : null,
              borderRadius: BorderRadius.circular(12),
              boxShadow: selected
                  ? [BoxShadow(color: gradient.colors.last.withValues(alpha: 0.28), blurRadius: 10, offset: const Offset(0, 4))]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 19, color: color),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 15)),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(color: RaeedColors.error, borderRadius: BorderRadius.circular(10)),
                    child: Text('$count',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, height: 1.6)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The parent's التربويات: the newest one as a big cover card, then the others as rows.
class ParentArticlesFeed extends StatelessWidget {
  const ParentArticlesFeed({super.key});

  @override
  Widget build(BuildContext context) {
    final store = ArticlesScope.of(context);
    if (store == null) return const SizedBox.shrink();
    if (!store.loaded) WidgetsBinding.instance.addPostFrameCallback((_) => store.load());
    final inbox = InboxScope.of(context);
    final fresh = {for (final n in inbox?.unreadArticles ?? const <AppNotification>[]) n.articleId};
    final list = store.published;
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () async {
        await store.load();
        await inbox?.load();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          if (list.isEmpty) ...[
            const SizedBox(height: 70),
            Center(
              child: Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(color: RaeedColors.violetSoft, shape: BoxShape.circle),
                child: const Icon(Icons.menu_book, size: 40, color: RaeedColors.violet),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              !store.loaded
                  ? 'جارٍ التحميل…'
                  : store.failed
                      ? 'تعذّر تحميل التربويات. اسحب للأسفل للمحاولة مجدداً.'
                      : 'لا توجد تربويات بعد.\nستجد هنا نصائح وتربويات من الأكاديمية.',
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: RaeedColors.grey, height: 1.6),
            ),
          ] else ...[
            FeaturedArticleCard(article: list.first, fresh: fresh.contains(list.first.id)),
            if (list.length > 1) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
                child: Text('تربويات سابقة',
                    style: text.labelLarge?.copyWith(color: RaeedColors.grey, fontWeight: FontWeight.w600)),
              ),
              for (final a in list.skip(1)) ...[
                ArticleRow(article: a, fresh: fresh.contains(a.id)),
                const SizedBox(height: 10),
              ],
            ],
          ],
        ],
      ),
    );
  }
}

/// A coloured stand-in for an article without a cover, the same colours each time.
class ArticleCoverPlaceholder extends StatelessWidget {
  const ArticleCoverPlaceholder({super.key, required this.seed, this.iconSize = 56});

  final String seed;
  final double iconSize;

  static const _palettes = [
    [Color(0xFF8FD3FE), Color(0xFF0090FC)],
    [Color(0xFFFFD08A), Color(0xFFF06C00)],
    [Color(0xFFC9C0FF), Color(0xFF7B5CFA)],
    [Color(0xFF9BE3D3), Color(0xFF2BA58F)],
  ];

  @override
  Widget build(BuildContext context) {
    final colors = _palettes[seed.codeUnits.fold<int>(0, (a, b) => a + b) % _palettes.length];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: colors,
        ),
      ),
      child: Center(child: Icon(Icons.menu_book, size: iconSize, color: Colors.white.withValues(alpha: 0.85))),
    );
  }
}

Widget _cover(Article a, {double iconSize = 56}) => a.coverPath == null
    ? ArticleCoverPlaceholder(seed: a.id, iconSize: iconSize)
    : ArticleImage(path: a.coverPath!);

class _GlassPill extends StatelessWidget {
  const _GlassPill(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(end: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          color: color ?? Colors.white.withValues(alpha: 0.25),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

/// The newest تربوية: its cover, with the title over it.
class FeaturedArticleCard extends StatelessWidget {
  const FeaturedArticleCard({super.key, required this.article, this.fresh = false});

  final Article article;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final a = article;
    final text = Theme.of(context).textTheme;
    return Material(
      key: Key('article-${a.id}'),
      elevation: 3,
      shadowColor: RaeedColors.ink.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openArticle(context, a),
        child: SizedBox(
          height: 250,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _cover(a, iconSize: 80),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    stops: [0, 0.65],
                    colors: [Color(0xDD0B143C), Color(0x000B143C)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      if (fresh) const _GlassPill('جديد', color: RaeedColors.error),
                      _GlassPill(a.readingLabel),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      a.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700, height: 1.4),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [a.authorName ?? 'المشرف العام', shortDate(a.shownDate ?? DateTime.now())].join(' · '),
                      style: text.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.9)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An older تربوية: a small cover beside the title and first lines.
class ArticleRow extends StatelessWidget {
  const ArticleRow({super.key, required this.article, this.fresh = false});

  final Article article;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final a = article;
    final text = Theme.of(context).textTheme;
    final date = a.shownDate;
    return Material(
      key: Key('article-${a.id}'),
      color: fresh ? RaeedColors.violetSoft : RaeedColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: fresh ? const Color(0xFFC9C0FF) : RaeedColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openArticle(context, a),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(width: 92, height: 92, child: _cover(a, iconSize: 34)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(a.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.45)),
                        ),
                        if (fresh)
                          Container(
                            width: 9,
                            height: 9,
                            margin: const EdgeInsetsDirectional.only(start: 6, top: 6),
                            decoration: const BoxDecoration(color: RaeedColors.error, shape: BoxShape.circle),
                          ),
                      ],
                    ),
                    if (a.excerpt.isNotEmpty)
                      Text(a.excerpt,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: RaeedColors.grey, height: 1.5)),
                    const SizedBox(height: 4),
                    Text(
                      [a.readingLabel, if (date != null) shortDate(date)].join(' · '),
                      style: text.labelSmall?.copyWith(color: RaeedColors.violet, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «اليوم», «أمس» or «02/12».
String shortDate(DateTime t) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(t.year, t.month, t.day);
  if (day == today) return 'اليوم';
  if (day == today.subtract(const Duration(days: 1))) return 'أمس';
  return '${t.day.toString().padLeft(2, '0')}/${t.month.toString().padLeft(2, '0')}';
}
