import 'package:flutter/material.dart';

import '../setup/models.dart';
import '../setup/setup_repository.dart';
import '../setup/widgets.dart';
import '../theme/raeed_theme.dart';
import '../widgets/form_error.dart';
import '../widgets/select_field.dart';
import '../widgets/pickers.dart';
import 'models.dart';
import 'sessions_screen.dart';
import 'widgets.dart';

Future<void> openSessionForm(BuildContext context, {Session? session, String? groupId}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => SessionFormScreen(session: session, groupId: groupId),
  ),
);

/// New session (once or weekly), or edit one. Parents of the group are notified when it
/// is saved, and the form shows them what they will receive.
class SessionFormScreen extends StatefulWidget {
  const SessionFormScreen({super.key, this.session, this.groupId});

  final Session? session;
  final String? groupId;

  @override
  State<SessionFormScreen> createState() => _SessionFormScreenState();
}

class _SessionFormScreenState extends State<SessionFormScreen> {
  final _form = GlobalKey<FormState>();
  late final SessionDraft? _initial = widget.session?.toDraft();
  late final _title = TextEditingController(text: _initial?.title);
  late final _address = TextEditingController(text: _initial?.address);
  late final _mapUrl = TextEditingController(text: _initial?.mapUrl);
  late final _dropoffPlace = TextEditingController(text: _initial?.dropoffPlace);
  late final _pickupPlace = TextEditingController(text: _initial?.pickupPlace);
  final _materialLabel = TextEditingController();
  final _materialUrl = TextEditingController();

  String? _groupId;
  late final Set<String> _instructors = {...?_initial?.instructorIds};
  late DateTime? _date = _initial?.date;
  late int? _start = _initial?.start;
  late int? _end = _initial?.end;
  late SessionPlace _place = _initial?.place ?? SessionPlace.samae;
  late int _floor = _initial?.floor ?? 0;
  late int? _dropoffTime = _initial?.dropoffTime;
  late int? _pickupTime = _initial?.pickupTime;
  late bool _remind = _initial?.remind ?? false;
  bool _weekly = false;
  final Set<int> _days = {};
  DateTime? _until;
  late final List<SessionMaterial> _materials = [...?_initial?.materials];
  String? _materialError;
  bool _busy = false;
  String? _error;

  bool get _editing => widget.session != null;

  /// Whether this edit changes the day, time or place, the only edits parents are told about.
  /// Title, instructors, materials or the reminder switch change nothing for them.
  bool get _moved {
    final i = _initial;
    if (i == null) return true;
    String? norm(String? v) => (v == null || v.trim().isEmpty) ? null : v.trim();
    return _date != i.date ||
        _start != i.start ||
        _end != i.end ||
        _place != i.place ||
        _floor != (i.floor ?? 0) ||
        norm(_address.text) != norm(i.address) ||
        norm(_pickupPlace.text) != norm(i.pickupPlace) ||
        _pickupTime != i.pickupTime;
  }

  @override
  void dispose() {
    for (final c in [_title, _address, _mapUrl, _dropoffPlace, _pickupPlace, _materialLabel, _materialUrl]) {
      c.dispose();
    }
    super.dispose();
  }

  SessionDraft _draft() => SessionDraft(
    groupId: _groupId!,
    title: _title.text.trim(),
    date: _date!,
    start: _start!,
    end: _end!,
    place: _place,
    floor: _floor,
    address: _address.text.trim(),
    mapUrl: _mapUrl.text.trim().isEmpty ? null : _mapUrl.text.trim(),
    dropoffPlace: _dropoffPlace.text.trim().isEmpty ? null : _dropoffPlace.text.trim(),
    dropoffTime: _dropoffTime,
    pickupPlace: _pickupPlace.text.trim(),
    pickupTime: _pickupTime,
    materials: _materials,
    instructorIds: _instructors.toList(),
    remind: _remind,
  );

  /// Keeps the chosen instructors who teach [group]; a group with one instructor picks them.
  void _fitInstructors(Group? group) {
    _instructors.retainAll(group?.instructorIds ?? const []);
    if (_instructors.isEmpty && group != null && group.instructorIds.length == 1) {
      _instructors.add(group.instructorIds.single);
    }
  }

  List<DateTime> get _dates =>
      !_weekly ? [?_date] : (_date == null || _until == null ? const [] : seriesDates(_date!, _until!, _days));

  /// Adds what is typed under تفاصيل النشاط: some text, a link, or both. False when the
  /// link is not valid.
  bool _addMaterial() {
    final url = _materialUrl.text.trim();
    final label = _materialLabel.text.trim();
    if (url.isEmpty && label.isEmpty) return true;
    if (url.isNotEmpty) {
      final uri = Uri.tryParse(url);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        setState(() => _materialError = 'الرابط يبدأ بـ https://');
        return false;
      }
    }
    setState(() {
      _materials.add(url.isEmpty
          ? SessionMaterial(kind: 'other', url: null, label: label)
          : SessionMaterial(kind: SessionMaterial.kindOf(url), url: url, label: label.isEmpty ? url : label));
      _materialError = null;
      _materialUrl.clear();
      _materialLabel.clear();
    });
    return true;
  }

  Future<void> _save() async {
    if (_busy) return;
    // Details typed without pressing «إضافة» are kept, not lost.
    if (!_addMaterial()) return;
    // Said next to the button too: the picker is at the top, often scrolled out of sight.
    final noInstructor = _instructors.isEmpty;
    setState(() => _error = noInstructor ? 'اختر مؤطراً واحداً على الأقل لهذا النشاط.' : null);
    if (!_form.currentState!.validate() || noInstructor) return;
    if (_weekly && _dates.isEmpty) return setState(() => _error = 'لا توجد أيام بين البداية والنهاية.');
    if (_dates.length > 150) return setState(() => _error = 'سلسلة طويلة جداً. اختر تاريخ نهاية أقرب.');
    var upcoming = false;
    if (_editing && widget.session!.seriesId != null) {
      final choice = await askSeriesScope(context, action: 'تعديل');
      if (choice == null || !mounted) return;
      upcoming = choice;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final store = InstructorScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (_editing) {
        await store.updateSession(widget.session!, _draft(), upcoming: upcoming);
      } else {
        await store.createSessions(_draft(), _dates, _weekly ? _days : null);
      }
      if (!mounted) return;
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('حُفظ النشاط ✓')));
    } on SetupError catch (e) {
      if (mounted) setState(() => _error = setupFailureMessage(e.failure));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = InstructorScope.of(context);
    final data = store.data;
    final groups = data.groups;
    if (_groupId == null) {
      _groupId = widget.session?.groupId ?? widget.groupId ?? (groups.length == 1 ? groups.single.id : null);
      if (_groupId != null) _fitInstructors(data.group(_groupId!));
    }
    final text = Theme.of(context).textTheme;
    final group = _groupId == null ? null : data.group(_groupId!);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_editing ? 'تعديل النشاط' : 'نشاط جديد'),
            if (group != null)
              Text([group.name, ?group.ageLabel].join(' · '), style: text.bodySmall?.copyWith(color: RaeedColors.grey)),
          ],
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              if (store.offline) ...[
                const OfflineBanner(text: 'لا يوجد إنترنت. إنشاء الأنشطة وتعديلها يحتاج اتصالاً.'),
                const SizedBox(height: 10),
              ],
              if (!_editing && groups.length > 1) ...[
                SelectField<String>(
                  key: const Key('session-group'),
                  label: 'الفئة',
                  searchHint: 'ابحث باسم الفئة',
                  options: [for (final g in groups) SelectOption(g.id, g.name)],
                  value: _groupId,
                  onChanged: (v) => setState(() {
                    _groupId = v;
                    _fitInstructors(v == null ? null : data.group(v));
                  }),
                  validator: (v) => v == null ? 'اختر الفئة' : null,
                ),
                const SizedBox(height: 14),
              ],
              if (group != null) ...[
                _InstructorPicker(
                  // A new key per group so the error clears when the group changes.
                  key: Key('session-instructors-${group.id}'),
                  group: group,
                  names: data.staffNames,
                  selected: _instructors,
                  onChanged: (id, on) => setState(() => on ? _instructors.add(id) : _instructors.remove(id)),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                key: const Key('session-title'),
                controller: _title,
                decoration: const InputDecoration(labelText: 'النشاط', hintText: 'حفظ سورة الملك'),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'اكتب النشاط' : null,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              DateField(
                key: const Key('session-date'),
                label: _weekly ? 'أول نشاط' : 'التاريخ',
                value: _date,
                required: true,
                upcoming: true,
                firstDate: DateTime(2026),
                onChanged: (d) => setState(() {
                  _date = d;
                  if (_weekly && _days.isEmpty) _days.add(dayOfWeek(d));
                }),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TimeField(
                      fieldKey: const Key('session-start'),
                      label: 'من',
                      value: _start,
                      required: true,
                      onChanged: (t) => setState(() {
                        final length = _start != null && _end != null ? _end! - _start! : 90;
                        _start = t;
                        _end = (t + length).clamp(0, 24 * 60 - 1);
                      }),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TimeField(
                      fieldKey: const Key('session-end'),
                      label: 'إلى',
                      value: _end,
                      required: true,
                      validator: (t) => t != null && _start != null && t <= _start! ? 'بعد البداية' : null,
                      onChanged: (t) => setState(() => _end = t),
                    ),
                  ),
                ],
              ),
              const SectionLabel('المكان'),
              SegmentedButton<SessionPlace>(
                key: const Key('session-place'),
                segments: const [
                  ButtonSegment(value: SessionPlace.samae, label: Text('جمعية سماء')),
                  ButtonSegment(value: SessionPlace.away, label: Text('خارج المقر')),
                ],
                selected: {_place},
                onSelectionChanged: (v) => setState(() => _place = v.first),
              ),
              const SizedBox(height: 10),
              if (_place == SessionPlace.samae)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in floors.entries)
                      ChoiceChip(
                        key: Key('floor-${f.key}'),
                        label: Text(f.value),
                        selected: _floor == f.key,
                        onSelected: (_) => setState(() => _floor = f.key),
                      ),
                  ],
                )
              else ...[
                TextFormField(
                  key: const Key('session-address'),
                  controller: _address,
                  decoration: const InputDecoration(labelText: 'العنوان', hintText: 'حديقة الجامعة العربية'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? 'اكتب العنوان' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _mapUrl,
                  keyboardType: TextInputType.url,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(labelText: 'رابط الخريطة (اختياري)'),
                ),
                const SectionLabel('التسليم: أين ومتى يُحضر الطفل؟'),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _dropoffPlace,
                        decoration: const InputDecoration(labelText: 'المكان'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TimeField(
                        label: 'الساعة',
                        value: _dropoffTime,
                        onChanged: (t) => setState(() => _dropoffTime = t),
                      ),
                    ),
                  ],
                ),
                const SectionLabel('الاستلام: أين ومتى يُستلم الطفل؟'),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        key: const Key('pickup-place'),
                        controller: _pickupPlace,
                        decoration: const InputDecoration(labelText: 'المكان', hintText: 'أمام جمعية سماء'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'اكتب المكان' : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TimeField(
                        fieldKey: const Key('pickup-time'),
                        label: 'الساعة',
                        value: _pickupTime,
                        required: true,
                        onChanged: (t) => setState(() => _pickupTime = t),
                      ),
                    ),
                  ],
                ),
              ],
              if (!_editing) ...[
                const SectionLabel('التكرار'),
                SegmentedButton<bool>(
                  key: const Key('session-repeat'),
                  segments: const [
                    ButtonSegment(value: false, label: Text('مرة واحدة')),
                    ButtonSegment(value: true, label: Text('أسبوعياً')),
                  ],
                  selected: {_weekly},
                  onSelectionChanged: (v) => setState(() {
                    _weekly = v.first;
                    if (_weekly && _days.isEmpty && _date != null) _days.add(dayOfWeek(_date!));
                  }),
                ),
                if (_weekly) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (var d = 0; d < 7; d++)
                        FilterChip(
                          key: Key('day-$d'),
                          label: Text(weekdayNames[d]),
                          selected: _days.contains(d),
                          onSelected: (on) => setState(() => on ? _days.add(d) : _days.remove(d)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  DateField(
                    key: const Key('session-until'),
                    label: 'ينتهي في',
                    value: _until,
                    required: true,
                    upcoming: true,
                    firstDate: _date ?? DateTime(2026),
                    onChanged: (d) => setState(() => _until = d),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _repeatSummary(),
                    key: const Key('repeat-summary'),
                    style: text.bodySmall?.copyWith(color: RaeedColors.blue, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                key: const Key('session-remind'),
                contentPadding: EdgeInsets.zero,
                secondary: const Icon(Icons.notifications_active_outlined),
                title: const Text('تذكير قبل النشاط بـ5 ساعات'),
                subtitle: const Text('يصل للمؤطرين ولأولياء أمور أطفال الفئة'),
                value: _remind,
                onChanged: (v) => setState(() => _remind = v),
              ),
              const SectionLabel('تفاصيل النشاط (اختياري)'),
              for (var i = 0; i < _materials.length; i++)
                MaterialRow(material: _materials[i], onRemove: () => setState(() => _materials.removeAt(i))),
              TextField(
                key: const Key('material-label'),
                controller: _materialLabel,
                minLines: 1,
                maxLines: 4,
                decoration: const InputDecoration(labelText: 'تفاصيل النشاط', hintText: 'تلاوة سورة الملك'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('material-url'),
                      controller: _materialUrl,
                      keyboardType: TextInputType.url,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(labelText: 'رابط YouTube أو Drive (اختياري)', errorText: _materialError),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(key: const Key('add-material'), onPressed: () => _addMaterial(), child: const Text('إضافة')),
                ],
              ),
              if (!_editing && _weekly && _materials.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'تُرفق التفاصيل بالنشاط الأول. أضف تفاصيل كل نشاط من صفحته.',
                    style: text.bodySmall?.copyWith(color: RaeedColors.grey),
                  ),
                ),
              const SectionLabel('ما سيصل لأولياء الأمور'),
              _Preview(
                text: _previewText(data),
                parents: _groupId == null ? 0 : data.parentCount(_groupId!),
                silent: _editing && !_moved,
              ),
              if (_error != null) ...[const SizedBox(height: 12), FormError(_error!)],
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('save-session'),
                onPressed: _busy ? null : _save,
                child: _busy ? const ButtonSpinner() : const Text('حفظ وإشعار'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _repeatSummary() {
    if (_days.isEmpty) return 'اختر يوماً واحداً على الأقل.';
    final names = [for (final d in _days.toList()..sort()) weekdayNames[d]].join(' و');
    if (_until == null) return 'كل $names · اختر تاريخ النهاية.';
    final n = _dates.length;
    return 'كل $names حتى ${formatDate(_until!)} · ${countLabel(n, one: 'نشاط واحد', two: 'نشاطان', few: 'أنشطة', many: 'نشاطاً')}';
  }

  String _previewText(InstructorSnapshot data) {
    final title = _title.text.trim().isEmpty ? 'النشاط' : _title.text.trim();
    final when = [
      if (_date != null) '${_date!.day.toString().padLeft(2, '0')}/${_date!.month.toString().padLeft(2, '0')}',
      if (_start != null) formatTime(_start!),
    ].join(' · ');
    final verb = _editing ? 'تغيير موعد' : (_weekly ? 'حصص جديدة' : 'حصة جديدة');
    final kid = _groupId == null ? null : data.childrenIn(_groupId!).firstOrNull;
    final name = kid == null ? 'اسم الطفل' : kid.fullName.split(' ').first;
    return '$verb · $name\n$title${when.isEmpty ? '' : ' · $when'}';
  }
}

/// The group's instructors as chips; at least one must be chosen to run the session.
class _InstructorPicker extends StatelessWidget {
  const _InstructorPicker({
    super.key,
    required this.group,
    required this.names,
    required this.selected,
    required this.onChanged,
  });

  final Group group;
  final Map<String, String> names;
  final Set<String> selected;
  final void Function(String id, bool on) onChanged;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return FormField<void>(
      validator: (_) => group.instructorIds.isEmpty
          ? 'لا مؤطرين في هذه الفئة. أسندهم من الإعداد ثم الفئات.'
          : selected.isEmpty
          ? 'اختر مؤطراً واحداً على الأقل'
          : null,
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('المؤطرون', style: text.labelLarge),
          const SizedBox(height: 6),
          if (group.instructorIds.isEmpty)
            Text('لم يُسند أي مؤطر لهذه الفئة بعد.', style: text.bodySmall?.copyWith(color: RaeedColors.grey))
          else
            MultiSelectField<String>(
              title: 'المؤطرون',
              searchHint: 'ابحث باسم المؤطر',
              options: [
                for (final id in group.instructorIds) SelectOption(id, names[id] ?? 'مؤطر', key: Key('instructor-$id')),
              ],
              selected: selected,
              onChanged: (id, on) {
                onChanged(id, on);
                state.didChange(null);
              },
            ),
          if (state.errorText != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(state.errorText!, style: text.bodySmall?.copyWith(color: RaeedColors.error)),
            ),
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.text, required this.parents, this.silent = false});

  final String text;
  final int parents;

  /// An edit that keeps the day, time and place: parents are not notified.
  final bool silent;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    if (silent) {
      return Container(
        key: const Key('notification-preview'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: RaeedColors.surfaceAlt, borderRadius: BorderRadius.circular(12)),
        child: Text(
          'لن يصل إشعار لأولياء الأمور: يُشعَرون فقط إذا تغيّر اليوم أو الوقت أو المكان. '
          'المؤطرون المعنيون يُشعَرون بتعيينهم.',
          style: style.bodyMedium,
        ),
      );
    }
    return Container(
      key: const Key('notification-preview'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: RaeedColors.surfaceAlt, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            parents == 0
                ? 'لا يوجد أولياء أمور مسجّلون في هذه الفئة بعد.'
                : 'إشعار · ${countLabel(parents, one: 'ولي أمر واحد', two: 'وليّا أمر', few: 'أولياء أمور', many: 'ولي أمر')}',
            style: style.labelMedium?.copyWith(color: RaeedColors.grey),
          ),
          const SizedBox(height: 4),
          Text(text, style: style.bodyMedium),
          const SizedBox(height: 4),
          Text('يُرسل الإشعار عند الحفظ فقط.', style: style.bodySmall?.copyWith(color: RaeedColors.grey)),
        ],
      ),
    );
  }
}

/// A time shown as 17:00; tapping opens the hour and minute buttons.
class TimeField extends StatelessWidget {
  const TimeField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.fieldKey,
    this.required = false,
    this.validator,
  });

  final String label;
  final int? value;
  final ValueChanged<int> onChanged;
  final Key? fieldKey;
  final bool required;
  final String? Function(int?)? validator;

  @override
  Widget build(BuildContext context) {
    return FormField<int>(
      key: fieldKey,
      initialValue: value,
      validator: (_) => required && value == null ? 'اختر الساعة' : validator?.call(value),
      builder: (state) => InkWell(
        onTap: () async {
          final t = await showTimeSheet(context, title: label, initial: value);
          if (t != null) {
            onChanged(t);
            state.didChange(t);
          }
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: state.errorText,
            suffixIcon: const Icon(Icons.schedule),
          ),
          child: Text(
            value == null ? '' : formatTime(value!),
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.end,
          ),
        ),
      ),
    );
  }
}
