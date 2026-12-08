import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../setup/setup_repository.dart';
import 'instructor_repository.dart';
import 'models.dart';

/// The instructor's data. Everything is read online, and a copy is kept on the phone.
/// Attendance is the one thing written offline: it is saved on the phone first, then
/// sent by a waiting list as soon as there is a connection.
///
/// An advisor opens the same store over every group, and a category supervisor (مشرف
/// الفئة) over theirs, to plan sessions. Only the instructors picked for a session take
/// its attendance and write observations on it.
class InstructorStore extends ChangeNotifier {
  InstructorStore(this._repo, this._prefs, {this.retryEvery = const Duration(seconds: 30), DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final InstructorRepository _repo;
  final SharedPreferences _prefs;
  final DateTime Function() _clock;

  /// How long to wait before sending the waiting list again after a failure. Null turns
  /// the timer off (tests).
  final Duration? retryEvery;

  String? _personId;
  StaffView _view = StaffView.teaching;
  InstructorSnapshot _data = const InstructorSnapshot();
  bool _loaded = false;
  bool _loading = false;
  bool _offline = false;
  SetupFailure? _loadFailure;
  List<AttendanceRecord> _pending = [];
  Map<String, DateTime> _sent = {};
  Timer? _retry;

  InstructorSnapshot get data => _data;
  String? get personId => _personId;

  StaffView get view => _view;

  /// Opened by an advisor or a category supervisor: sessions can be planned, attendance
  /// is left to the instructors.
  bool get schedules => _view != StaffView.teaching;

  /// Whether the signed-in person runs [s]: picked for it, or nobody was picked and they
  /// teach its group.
  bool runs(Session s) => _data.runs(s, _personId);

  /// Whether the signed-in person takes [s]'s attendance and writes observations on it.
  /// Nobody does on a session that a نشاط نوعي replaces.
  bool canRecord(Session s) => _view == StaffView.teaching && runs(s) && _data.replacedBy(s) == null;

  /// Whether the signed-in person plans أنشطة نوعية: the advisor for every فئة, a مشرف
  /// الفئة for theirs.
  bool get plansActivities => schedules && _data.groups.isNotEmpty;

  /// Whether they may change [a]: the advisor, or a مشرف الفئة who supervises every فئة
  /// it is for.
  bool canManageActivity(SpecialActivity a) =>
      _view == StaffView.all ||
      (_view == StaffView.supervising &&
          a.groupIds.isNotEmpty &&
          a.groupIds.every((g) => _data.group(g) != null));

  /// Staff take an activity's attendance from its first day, for the children of their
  /// groups.
  bool canRecordActivity(SpecialActivity a) =>
      !a.cancelled &&
      !a.startsAt.isAfter(_clock().add(const Duration(minutes: 30))) &&
      _data.childrenOf(a).isNotEmpty;

  /// True once there is something to show, from the server or from the phone.
  bool get loaded => _loaded;
  bool get loading => _loading;

  /// The last try to reach the server failed for lack of a connection.
  bool get offline => _offline;
  SetupFailure? get loadFailure => _loadFailure;
  DateTime now() => _clock();

  /// Attendance saved on the phone and not yet on the server.
  List<AttendanceRecord> get pending => List.unmodifiable(_pending);

  /// Sessions whose attendance is waiting to be sent.
  Set<String> get waitingSessions => {for (final r in _pending) r.sessionId};

  /// When each session's attendance last reached the server, for this week.
  Map<String, DateTime> get sent => Map.unmodifiable(_sent);

  String get _cacheKey => switch (_view) {
    StaffView.all => 'advisor_sessions_cache_$_personId',
    StaffView.supervising => 'supervisor_cache_$_personId',
    StaffView.teaching => 'instructor_cache_$_personId',
  };
  String get _pendingKey => 'attendance_pending_$_personId';
  String get _sentKey => 'attendance_sent_$_personId';

  /// Opens [personId]'s data: the copy on the phone at once, then the server's. [view]
  /// picks the groups: taught, supervised, or every one for an advisor.
  Future<void> start(String personId, {StaffView view = StaffView.teaching}) async {
    if (_personId != personId || _view != view) {
      _personId = personId;
      _view = view;
      _data = const InstructorSnapshot();
      _loaded = false;
      _loadFailure = null;
      _readPhone();
      notifyListeners();
    }
    await refresh();
  }

  /// Sends anything waiting, then reloads from the server.
  Future<void> refresh() async {
    if (_personId == null) return;
    _loading = true;
    notifyListeners();
    try {
      await _send();
      final fresh = await _repo.load(_personId!, view: _view);
      _data = _withPending(fresh);
      _loaded = true;
      _offline = false;
      _loadFailure = null;
      await _prefs.setString(_cacheKey, jsonEncode(_data.toJson()));
    } on SetupError catch (e) {
      if (e.failure == SetupFailure.offline) _offline = true;
      if (!_loaded) _loadFailure = e.failure;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Saves the sheet on the phone, then tries to send it.
  /// [openedAt] is when the sheet was opened: the time a first recording took goes to
  /// the pilot metrics.
  Future<void> saveAttendance(String sessionId, Map<String, AttendanceStatus> statuses, {DateTime? openedAt}) async {
    final existing = _data.attendanceFor(sessionId);
    final at = _clock();
    if (openedAt != null && existing.isEmpty) {
      final seconds = at.difference(openedAt).inSeconds.clamp(0, 86400);
      // Best effort: a sheet saved offline is simply not timed.
      unawaited(_repo.logSheet(sessionId, seconds).catchError((_) {}));
    }
    final records = [
      for (final e in statuses.entries)
        AttendanceRecord(
          id: existing[e.key]?.id ?? newId(),
          sessionId: sessionId,
          childId: e.key,
          status: e.value,
          recordedBy: _personId!,
          recordedAt: at,
        ),
    ];
    bool same(AttendanceRecord a, AttendanceRecord b) => a.sessionId == b.sessionId && a.childId == b.childId;
    _pending = [..._pending.where((p) => !records.any((r) => same(p, r))), ...records];
    _data = _data.copyWith(attendance: [..._data.attendance.where((a) => !records.any((r) => same(a, r))), ...records]);
    await _savePhone();
    notifyListeners();
    if (await _send()) await refresh();
  }

  /// Sends the waiting list now. True when nothing is left waiting.
  Future<bool> sendNow() async {
    final done = await _send();
    notifyListeners();
    if (done) await refresh();
    return done;
  }

  Future<bool> _send() async {
    if (_pending.isEmpty) return true;
    final batch = List.of(_pending);
    try {
      await _repo.pushAttendance(batch);
    } on SetupError catch (e) {
      if (e.failure == SetupFailure.offline) {
        _offline = true;
        _scheduleRetry();
        return false;
      }
      if (e.failure != SetupFailure.notAllowed) rethrow;
      // Something in the batch was refused for good (the person does not run that
      // session): send the records one by one and drop the refused ones, so they do not
      // hold back the rest.
      for (final r in batch) {
        try {
          await _repo.pushAttendance([r]);
        } on SetupError catch (e) {
          if (e.failure != SetupFailure.notAllowed) rethrow;
        }
      }
    }
    _offline = false;
    _pending = _pending.where((p) => !batch.contains(p)).toList();
    final at = _clock();
    for (final r in batch) {
      _sent[r.sessionId] = at;
    }
    _sent.removeWhere((_, t) => at.difference(t).inDays > 7);
    await _savePhone();
    return _pending.isEmpty;
  }

  void _scheduleRetry() {
    if (retryEvery == null || (_retry?.isActive ?? false)) return;
    _retry = Timer(retryEvery!, () => sendNow());
  }

  /// Throws [SetupError]. Returns the first session's id.
  Future<String> createSessions(SessionDraft draft, List<DateTime> dates, Set<int>? weekdays) async {
    final id = await _repo.createSessions(draft, dates, weekdays);
    await refresh();
    return id;
  }

  /// Throws [SetupError].
  Future<void> updateSession(Session s, SessionDraft draft, {required bool upcoming}) async {
    await _repo.updateSessions(s.id, draft, upcoming: upcoming);
    if (!_sameMaterials(s.materials, draft.materials)) await _repo.setMaterials(s.id, draft.materials);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> cancelSession(Session s, String reason, {required bool upcoming}) async {
    await _repo.cancelSessions(s.id, reason, upcoming: upcoming);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> deleteSessions(Session s, {required bool upcoming}) async {
    await _repo.deleteSessions(s, upcoming: upcoming);
    await refresh();
  }

  /// Throws [SetupError]. Returns the new activity's id.
  Future<String> createActivity(SpecialActivity draft) async {
    final id = await _repo.createActivity(draft);
    await refresh();
    return id;
  }

  /// Throws [SetupError].
  Future<void> updateActivity(SpecialActivity draft) async {
    await _repo.updateActivity(draft);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> cancelActivity(SpecialActivity a, String reason) async {
    await _repo.cancelActivity(a.id, reason);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> deleteActivity(SpecialActivity a) async {
    await _repo.deleteActivity(a.id);
    await refresh();
  }

  /// Sends the activity's attendance at once (it is not kept offline). Throws [SetupError].
  Future<void> saveActivityAttendance(SpecialActivity a, Map<String, AttendanceStatus> statuses) async {
    await _repo.saveActivityAttendance(a.id, statuses);
    _data = _data.copyWith(
      activityAttendance: [
        ..._data.activityAttendance.where((r) => r.activityId != a.id || !statuses.containsKey(r.childId)),
        for (final e in statuses.entries) ActivityAttendance(activityId: a.id, childId: e.key, status: e.value),
      ],
    );
    notifyListeners();
    unawaited(refresh());
  }

  /// Throws [SetupError].
  Future<List<ChildNote>> notesFor(String childId) => _repo.notesFor(childId);

  /// Throws [SetupError].
  Future<void> addNote(String childId, String body) => _repo.addNote(childId, body);

  /// Throws [SetupError].
  Future<List<SessionObservation>> observationsFor(String sessionId) => _repo.observationsFor(sessionId);

  /// The last two months' observations on this view's groups. Throws [SetupError].
  Future<List<SessionObservation>> recentObservations() => _repo.recentObservations(
    [for (final g in _data.groups) g.id],
    _clock().subtract(const Duration(days: 60)),
  );

  /// Throws [SetupError].
  Future<void> addObservation(String sessionId, String body) => _repo.addObservation(sessionId, body);

  /// Throws [SetupError].
  Future<void> deleteObservation(String id) => _repo.deleteObservation(id);

  /// Tells the category supervisor that the signed-in instructor will miss [s]. Throws
  /// [SetupError].
  Future<void> reportAbsence(Session s, String reason) async {
    await _repo.reportAbsence(s.id, reason);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> withdrawAbsence(InstructorAbsence a) async {
    await _repo.withdrawAbsence(a.id);
    await refresh();
  }

  /// Whether the signed-in مشرف الفئة may record an instructor's absence from [s]: a
  /// session of their فئة, not cancelled nor replaced by a نشاط نوعي.
  bool canRecordInstructorAbsence(Session s) =>
      _view == StaffView.supervising && !s.cancelled && _data.replacedBy(s) == null && _data.group(s.groupId) != null;

  /// The instructors who run [s]: those picked for it, or else the teachers of its group.
  List<String> runnersOf(Session s) =>
      s.instructorIds.isNotEmpty ? s.instructorIds : (_data.group(s.groupId)?.instructorIds ?? const []);

  /// The مشرف الفئة records that [personId] is absent from [s]. Throws [SetupError].
  Future<void> recordInstructorAbsence(Session s, String personId, String? reason) async {
    await _repo.recordInstructorAbsence(s.id, personId, reason);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> logAttempt(AbsenceAlert a) async {
    await _repo.logAttempt(a.id);
    await refresh();
  }

  /// Throws [SetupError].
  Future<void> closeAlert(AbsenceAlert a, String reason) async {
    await _repo.closeAlert(a.id, reason);
    await refresh();
  }

  /// Signed out: forget the data in memory. The waiting list stays on the phone and is
  /// sent at the next sign-in.
  void clear() {
    _retry?.cancel();
    _personId = null;
    _view = StaffView.teaching;
    _data = const InstructorSnapshot();
    _loaded = false;
    _pending = [];
    _sent = {};
    notifyListeners();
  }

  InstructorSnapshot _withPending(InstructorSnapshot fresh) {
    if (_pending.isEmpty) return fresh;
    bool waiting(AttendanceRecord a) => _pending.any((p) => p.sessionId == a.sessionId && p.childId == a.childId);
    return fresh.copyWith(attendance: [...fresh.attendance.where((a) => !waiting(a)), ..._pending]);
  }

  void _readPhone() {
    try {
      final cache = _prefs.getString(_cacheKey);
      if (cache != null) {
        _data = InstructorSnapshot.fromJson(jsonDecode(cache) as Map<String, dynamic>);
        _loaded = true;
      }
      _pending = [
        for (final r in jsonDecode(_prefs.getString(_pendingKey) ?? '[]') as List)
          AttendanceRecord.fromJson(r as Map<String, dynamic>),
      ];
      _sent = {
        for (final e in (jsonDecode(_prefs.getString(_sentKey) ?? '{}') as Map).entries)
          e.key as String: DateTime.parse(e.value as String),
      };
      _data = _withPending(_data);
    } catch (_) {
      // A copy from an older version of the app: start again from the server.
      _data = const InstructorSnapshot();
      _loaded = false;
    }
  }

  Future<void> _savePhone() async {
    await _prefs.setString(_pendingKey, jsonEncode([for (final r in _pending) r.toJson()]));
    await _prefs.setString(_sentKey, jsonEncode({for (final e in _sent.entries) e.key: e.value.toIso8601String()}));
    await _prefs.setString(_cacheKey, jsonEncode(_data.toJson()));
  }

  static bool _sameMaterials(List<SessionMaterial> a, List<SessionMaterial> b) =>
      a.length == b.length &&
      [for (var i = 0; i < a.length; i++) a[i].url == b[i].url && a[i].label == b[i].label].every((x) => x);

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }
}

final _random = Random.secure();

/// A random (version 4) UUID.
String newId() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}
