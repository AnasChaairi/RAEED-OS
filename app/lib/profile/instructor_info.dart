import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../auth/phone.dart';
import '../auth/session_scope.dart';
import '../instructor/widgets.dart';
import '../roles/app_role.dart';
import '../setup/models.dart';
import '../setup/setup_repository.dart';
import '../setup/widgets.dart';
import '../theme/raeed_theme.dart';

/// What an مؤطر wrote in «معلوماتي». The full name and the current فئة are not here: they
/// come from the account, so they follow the general supervisor's changes.
class InstructorInfo {
  const InstructorInfo({
    required this.personId,
    this.joinedYear,
    this.workField,
    this.council,
    this.interests,
    this.trainingNeeds,
    this.updatedAt,
  });

  final String personId;

  /// سنة الالتحاق بالأكاديمية.
  final int? joinedYear;

  /// مجال العمل أو الدراسة.
  final String? workField;

  /// الجلسة / المجلس.
  final String? council;

  /// الاهتمامات.
  final String? interests;

  /// احتياجات التدريب.
  final String? trainingNeeds;
  final DateTime? updatedAt;

  /// Nothing filled in yet.
  bool get isEmpty =>
      joinedYear == null &&
      [workField, council, interests, trainingNeeds].every((v) => v == null);

  factory InstructorInfo.fromJson(Map<String, dynamic> j) => InstructorInfo(
    personId: j['person_id'] as String,
    joinedYear: (j['joined_year'] as num?)?.toInt(),
    workField: _clean(j['work_field'] as String?),
    council: _clean(j['council'] as String?),
    interests: _clean(j['interests'] as String?),
    trainingNeeds: _clean(j['training_needs'] as String?),
    updatedAt: j['updated_at'] == null
        ? null
        : DateTime.parse(j['updated_at'] as String).toLocal(),
  );

  Map<String, dynamic> toJson() => {
    'person_id': personId,
    'joined_year': joinedYear,
    'work_field': _clean(workField),
    'council': _clean(council),
    'interests': _clean(interests),
    'training_needs': _clean(trainingNeeds),
  };
}

String? _clean(String? v) {
  final t = v?.trim();
  return t == null || t.isEmpty ? null : t;
}

/// «معلوماتي». Every call throws [SetupError].
abstract interface class InstructorInfoRepository {
  /// The rows the caller may read: their own, their فئة's instructors (مشرف الفئة), or
  /// everyone's (مشرف عام). By person id.
  Future<Map<String, InstructorInfo>> loadAll();

  /// One person's, or null when they have not filled it in (or the caller may not read it).
  Future<InstructorInfo?> load(String personId);

  /// The caller's own.
  Future<InstructorInfo> save(InstructorInfo info);
}

class SupabaseInstructorInfoRepository implements InstructorInfoRepository {
  SupabaseInstructorInfoRepository(this._db);

  final SupabaseClient _db;

  @override
  Future<Map<String, InstructorInfo>> loadAll() => guardSupabase(() async {
    final rows = await _db.from('instructor_profiles').select();
    return {
      for (final r in rows)
        r['person_id'] as String: InstructorInfo.fromJson(r),
    };
  });

  @override
  Future<InstructorInfo?> load(String personId) => guardSupabase(() async {
    final row = await _db
        .from('instructor_profiles')
        .select()
        .eq('person_id', personId)
        .maybeSingle();
    return row == null ? null : InstructorInfo.fromJson(row);
  });

  @override
  Future<InstructorInfo> save(InstructorInfo info) => guardSupabase(() async {
    final row = await _db
        .from('instructor_profiles')
        .upsert(info.toJson())
        .select()
        .single();
    return InstructorInfo.fromJson(row);
  });
}

/// Hands the «معلوماتي» repository to the screens. Null in tests that do not cover it.
class InstructorInfoScope extends InheritedWidget {
  const InstructorInfoScope({
    super.key,
    required this.repo,
    required super.child,
  });

  final InstructorInfoRepository? repo;

  static InstructorInfoRepository? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InstructorInfoScope>()?.repo;

  @override
  bool updateShouldNotify(InstructorInfoScope old) => old.repo != repo;
}

// The instructor's «معلوماتي» tab ---------------------------------------------------------------

/// The مؤطر's own space: name and فئة from the account, the rest theirs to fill and edit.
class MyInfoTab extends StatefulWidget {
  const MyInfoTab({super.key});

  @override
  State<MyInfoTab> createState() => _MyInfoTabState();
}

class _MyInfoTabState extends State<MyInfoTab> {
  final _form = GlobalKey<FormState>();
  final _year = TextEditingController();
  final _work = TextEditingController();
  final _council = TextEditingController();
  final _interests = TextEditingController();
  final _needs = TextEditingController();
  InstructorInfo? _saved;
  bool _loading = true;
  bool _busy = false;
  String? _loadError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _loadError == null && _saved == null) _load();
  }

  @override
  void dispose() {
    for (final c in [_year, _work, _council, _interests, _needs]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final repo = InstructorInfoScope.of(context);
    final id = SessionScope.read(context).profile?.id;
    if (repo == null || id == null) return setState(() => _loading = false);
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final info = await repo.load(id);
      if (!mounted) return;
      _fill(info);
      setState(() {
        _saved = info;
        _loading = false;
      });
    } on SetupError catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _loadError = setupFailureMessage(e.failure);
        });
      }
    }
  }

  void _fill(InstructorInfo? info) {
    _year.text = info?.joinedYear?.toString() ?? '';
    _work.text = info?.workField ?? '';
    _council.text = info?.council ?? '';
    _interests.text = info?.interests ?? '';
    _needs.text = info?.trainingNeeds ?? '';
  }

  Future<void> _save() async {
    final repo = InstructorInfoScope.of(context);
    final id = SessionScope.read(context).profile?.id;
    if (_busy || repo == null || id == null || !_form.currentState!.validate())
      return;
    final messenger = ScaffoldMessenger.of(context);
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final saved = await repo.save(
        InstructorInfo(
          personId: id,
          joinedYear: int.tryParse(_year.text.trim()),
          workField: _work.text,
          council: _council.text,
          interests: _interests.text,
          trainingNeeds: _needs.text,
        ),
      );
      if (!mounted) return;
      setState(() => _saved = saved);
      messenger.showSnackBar(const SnackBar(content: Text('حُفظت معلوماتك ✓')));
    } on SetupError catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(setupFailureMessage(e.failure))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final profile = SessionScope.of(context).profile;
    final data = InstructorScope.of(context).data;
    final groups = [
      for (final g in data.groups)
        if (!g.archived && g.instructorIds.contains(profile?.id)) g.name,
    ];
    if (_loading) return const Center(child: CircularProgressIndicator());
    return Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              color: RaeedColors.surfaceAlt,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    InitialAvatar(profile?.fullName ?? '', size: 52),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'هذه مساحتك الخاصة. تساعد معلوماتك الإشراف على معرفتك ومرافقتك في التكوين. '
                        'يطّلع عليها مشرف فئتك والمشرف العام فقط.',
                        style: text.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_loadError != null) ...[
              const SizedBox(height: 8),
              WarningCard(title: 'تعذّر تحميل معلوماتك', lines: [_loadError!]),
              TextButton(onPressed: _load, child: const Text('إعادة المحاولة')),
            ],
            const SizedBox(height: 12),
            _ReadOnlyField(
              key: const Key('info-name'),
              label: 'الإسم الكامل',
              value: profile?.fullName ?? '',
              note: 'من حسابك',
            ),
            const SizedBox(height: 12),
            _ReadOnlyField(
              key: const Key('info-group'),
              label: 'الفئة الحالية',
              value: groups.isEmpty ? 'لا فئة بعد' : groups.join('، '),
              note: 'يحدّدها الإشراف العام',
            ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('info-year'),
              controller: _year,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: const InputDecoration(
                labelText: 'سنة الالتحاق بالأكاديمية',
                hintText: 'مثال: 2021',
              ),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                final y = int.tryParse(t);
                if (y == null || y < 1950 || y > DateTime.now().year)
                  return 'اكتب سنة صحيحة، مثال: 2021';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('info-work'),
              controller: _work,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'مجال العمل أو الدراسة',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('info-council'),
              controller: _council,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'الجلسة / المجلس',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('info-interests'),
              controller: _interests,
              minLines: 2,
              maxLines: 5,
              maxLength: 1500,
              decoration: const InputDecoration(
                labelText: 'الاهتمامات',
                counterText: '',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('info-needs'),
              controller: _needs,
              minLines: 2,
              maxLines: 5,
              maxLength: 1500,
              decoration: const InputDecoration(
                labelText: 'احتياجات التدريب',
                hintText: 'ما الذي تودّ أن تتكوّن فيه؟',
                counterText: '',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('save-my-info'),
              onPressed: _busy || InstructorInfoScope.of(context) == null
                  ? null
                  : _save,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.save_outlined),
              label: const Text('حفظ معلوماتي'),
            ),
            if (_saved?.updatedAt case final at?) ...[
              const SizedBox(height: 8),
              Text(
                'آخر تحديث: ${formatDate(at)}',
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: RaeedColors.grey),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReadOnlyField extends StatelessWidget {
  const _ReadOnlyField({
    super.key,
    required this.label,
    required this.value,
    required this.note,
  });

  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        helperText: note,
        enabled: false,
        suffixIcon: const Icon(Icons.lock_outline, size: 18),
      ),
      child: Text(value, style: Theme.of(context).textTheme.bodyLarge),
    );
  }
}

// Reading it: مشرف الفئة and مشرف عام ----------------------------------------------------------

/// The fields an مؤطر filled in, read-only. [info] null: nothing filled in yet.
class InstructorInfoDetails extends StatelessWidget {
  const InstructorInfoDetails({
    super.key,
    required this.info,
    required this.groups,
  });

  final InstructorInfo? info;

  /// Their current فئات, from the account.
  final List<String> groups;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final i = info;
    Widget row(String label, String? value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: text.labelMedium?.copyWith(color: RaeedColors.grey),
          ),
          const SizedBox(height: 2),
          Text(
            value ?? '—',
            style: text.bodyLarge?.copyWith(
              color: value == null ? RaeedColors.grey : null,
            ),
          ),
        ],
      ),
    );
    return Card(
      key: const Key('instructor-info'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.badge_outlined,
                  color: RaeedColors.blue,
                  size: 20,
                ),
                const SizedBox(width: 6),
                Expanded(child: Text('معلوماته', style: text.titleSmall)),
                if (i?.updatedAt case final at?)
                  Text(
                    'حُدّثت ${formatDate(at)}',
                    style: text.bodySmall?.copyWith(color: RaeedColors.grey),
                  ),
              ],
            ),
            if (i == null || i.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'لم يعبّئ معلوماته بعد في «معلوماتي».',
                  key: const Key('instructor-info-empty'),
                  style: text.bodyMedium?.copyWith(color: RaeedColors.grey),
                ),
              ),
            row('الفئة الحالية', groups.isEmpty ? null : groups.join('، ')),
            if (i != null && !i.isEmpty) ...[
              row('سنة الالتحاق بالأكاديمية', i.joinedYear?.toString()),
              row('مجال العمل أو الدراسة', i.workField),
              row('الجلسة / المجلس', i.council),
              row('الاهتمامات', i.interests),
              row('احتياجات التدريب', i.trainingNeeds),
            ],
          ],
        ),
      ),
    );
  }
}

/// Loads one person's «معلوماتي» and shows it.
class InstructorInfoCard extends StatefulWidget {
  const InstructorInfoCard({
    super.key,
    required this.personId,
    required this.groups,
  });

  final String personId;
  final List<String> groups;

  @override
  State<InstructorInfoCard> createState() => _InstructorInfoCardState();
}

class _InstructorInfoCardState extends State<InstructorInfoCard> {
  Future<InstructorInfo?>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= InstructorInfoScope.of(context)?.load(widget.personId);
  }

  @override
  Widget build(BuildContext context) {
    if (_future == null)
      return InstructorInfoDetails(info: null, groups: widget.groups);
    return FutureBuilder<InstructorInfo?>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        if (snap.hasError) {
          final e = snap.error;
          return WarningCard(
            title: 'تعذّر تحميل معلوماته',
            lines: [
              e is SetupError
                  ? setupFailureMessage(e.failure)
                  : 'حاول مرة أخرى.',
            ],
          );
        }
        return InstructorInfoDetails(info: snap.data, groups: widget.groups);
      },
    );
  }
}

// The مشرف عام's المؤطرون tab ------------------------------------------------------------------

/// Every مؤطر, with their فئة and whether they filled in «معلوماتي». Tap for the details.
class InstructorsTab extends StatefulWidget {
  const InstructorsTab({super.key});

  @override
  State<InstructorsTab> createState() => _InstructorsTabState();
}

class _InstructorsTabState extends State<InstructorsTab> {
  Future<Map<String, InstructorInfo>>? _infos;

  /// The فئة picked in the filter; null shows everyone.
  String? _group;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _infos ??= _fetch();
  }

  Future<Map<String, InstructorInfo>> _fetch() async =>
      await InstructorInfoScope.of(context)?.loadAll() ??
      const <String, InstructorInfo>{};

  Future<void> _refresh() async {
    final next = _fetch();
    setState(() => _infos = next);
    await SetupScope.read(context).load();
    await next.catchError((_) => const <String, InstructorInfo>{});
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SetupLoadGate(
      builder: (context, data) => FutureBuilder<Map<String, InstructorInfo>>(
        future: _infos,
        builder: (context, snap) {
          final infos = snap.data ?? const <String, InstructorInfo>{};
          final groups = data.activeGroups;
          final all =
              data.people
                  .where((p) => p.roles.contains(AppRole.instructor))
                  .toList()
                ..sort((a, b) => a.fullName.compareTo(b.fullName));
          final shown = _group == null
              ? all
              : all
                    .where(
                      (p) =>
                          data
                              .groupsTaughtBy(p.id)
                              .any((g) => g.id == _group) ||
                          data
                              .groupsSupervisedBy(p.id)
                              .any((g) => g.id == _group),
                    )
                    .toList();
          final filled = all
              .where((p) => !(infos[p.id]?.isEmpty ?? true))
              .length;
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (snap.hasError)
                  WarningCard(
                    title: 'تعذّر تحميل معلومات المؤطرين',
                    lines: [
                      if (snap.error case SetupError(:final failure))
                        setupFailureMessage(failure)
                      else
                        'حاول مرة أخرى.',
                    ],
                  )
                else if (snap.connectionState == ConnectionState.done)
                  Text(
                    '$filled من ${all.length} عبّأوا «معلوماتي».',
                    key: const Key('instructors-filled'),
                    style: text.bodySmall?.copyWith(color: RaeedColors.grey),
                  ),
                if (groups.length > 1) ...[
                  const SizedBox(height: 8),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          key: const Key('instructors-all'),
                          label: const Text('الكل'),
                          selected: _group == null,
                          onSelected: (_) => setState(() => _group = null),
                        ),
                        for (final g in groups) ...[
                          const SizedBox(width: 6),
                          ChoiceChip(
                            key: Key('instructors-group-${g.id}'),
                            label: Text(g.name),
                            selected: _group == g.id,
                            onSelected: (_) => setState(
                              () => _group = _group == g.id ? null : g.id,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                if (shown.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'لا مؤطرين هنا بعد.',
                      style: TextStyle(color: RaeedColors.grey),
                    ),
                  ),
                for (final p in shown) ...[
                  _InstructorRow(
                    person: p,
                    data: data,
                    info: infos[p.id],
                    loaded: snap.hasData,
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _InstructorRow extends StatelessWidget {
  const _InstructorRow({
    required this.person,
    required this.data,
    required this.info,
    required this.loaded,
  });

  final Person person;
  final SetupSnapshot data;
  final InstructorInfo? info;
  final bool loaded;

  @override
  Widget build(BuildContext context) {
    final taught = data
        .groupsTaughtBy(person.id)
        .where((g) => !g.archived)
        .map((g) => g.name)
        .join('، ');
    final supervised = data
        .groupsSupervisedBy(person.id)
        .where((g) => !g.archived)
        .map((g) => g.name)
        .join('، ');
    final empty = info?.isEmpty ?? true;
    return SetupRow(
      key: Key('instructor-row-${person.id}'),
      leading: InitialAvatar(person.fullName),
      title: person.fullName,
      lines: [
        if (supervised.isNotEmpty) 'مشرف فئة: $supervised',
        if (taught.isNotEmpty)
          'الفئة: $taught'
        else if (supervised.isEmpty)
          'بلا فئة',
        if (loaded)
          empty
              ? 'لم يعبّئ معلوماته بعد'
              : [
                  if (info!.workField case final w?) w,
                  if (info!.joinedYear case final y?) 'التحق سنة $y',
                ].join(' · ').ifEmpty('عبّأ معلوماته'),
      ],
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => InstructorInfoScreen(person: person),
        ),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// One مؤطر, for the مشرف عام: how to reach them, their فئة, and their «معلوماتي».
class InstructorInfoScreen extends StatelessWidget {
  const InstructorInfoScreen({super.key, required this.person});

  final Person person;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final data = SetupScope.of(context).data;
    final taught = [
      for (final g in data.groupsTaughtBy(person.id))
        if (!g.archived) g.name,
    ];
    final supervised = [
      for (final g in data.groupsSupervisedBy(person.id))
        if (!g.archived) g.name,
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('المؤطر')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  InitialAvatar(person.fullName, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(person.fullName, style: text.titleMedium),
                        Text(
                          '\u2066${formatPhone(person.phone)}\u2069',
                          style: text.bodyMedium?.copyWith(
                            color: RaeedColors.grey,
                          ),
                        ),
                        if (supervised.isNotEmpty)
                          Text(
                            'مشرف فئة: ${supervised.join('، ')}',
                            style: text.bodySmall,
                          ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'اتصال',
                    onPressed: () =>
                        launchUrl(Uri.parse('tel:${person.phone}')),
                    icon: const Icon(Icons.call),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          InstructorInfoCard(personId: person.id, groups: taught),
        ],
      ),
    );
  }
}
