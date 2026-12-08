import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raeed_os/app.dart';
import 'package:raeed_os/auth/app_session.dart';
import 'package:raeed_os/instructor/instructor_store.dart';
import 'package:raeed_os/instructor/models.dart';
import 'package:raeed_os/instructor/session_form_screen.dart';
import 'package:raeed_os/instructor/widgets.dart';
import 'package:raeed_os/profile/instructor_info.dart';
import 'package:raeed_os/roles/app_role.dart';
import 'package:raeed_os/setup/models.dart';
import 'package:raeed_os/setup/setup_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_auth.dart';
import 'fake_homework.dart';
import 'fake_instructor.dart';
import 'fake_instructor_info.dart';
import 'fake_messages.dart';
import 'fake_setup.dart';
import 'fake_stage4.dart';

const me = '212612345678';
final now = DateTime(2027, 2, 6, 9, 41);
final today = DateTime(2027, 2, 6);

class Opened {
  Opened(this.repo, this.store, this.auth, this.session);

  final FakeInstructorRepository repo;
  final InstructorStore store;
  final FakeAuthRepository auth;
  final AppSession session;
}

/// Signs in as an instructor of فئة النجوم on a tall phone, or as an advisor with [role].
/// Keeps what is already on the phone unless [fresh].
Future<Opened> openInstructor(
  WidgetTester tester, {
  FakeInstructorRepository? repo,
  bool fresh = true,
  bool offline = false,
  AppRole role = AppRole.instructor,
  FakeMessagesRepository? messages,
  FakeHomeworkRepository? homework,
  FakeInstructorInfoRepository? instructorInfo,
}) async {
  tester.view.physicalSize = const Size(1170, 2600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  if (fresh) SharedPreferences.setMockInitialValues({});
  final auth = FakeAuthRepository(
    accounts: {
      me: FakeAccount(fullName: 'ياسين', password: 'secret-pass', roles: {role}),
    },
    signedInAs: me,
  )..offline = offline;
  repo ??= seededInstructorRepo(me: me, today: today);
  repo.offline = offline;
  final prefs = await SharedPreferences.getInstance();
  final session = AppSession(auth, prefs);
  final store = InstructorStore(repo, prefs, retryEvery: null, clock: () => now);
  final extra = stage4(prefs, clock: () => now);
  await tester.pumpWidget(
    RaeedApp(
      session: session,
      setup: SetupStore(FakeSetupRepository()),
      instructor: store,
      parent: extra.parent,
      stats: extra.stats,
      profiles: extra.profiles,
      push: extra.push,
      messages: messages,
      homework: homework,
      instructorInfo: instructorInfo,
    ),
  );
  await session.start();
  await tester.pumpAndSettle();
  return Opened(repo, store, auth, session);
}

Future<void> tab(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Today opens on the session about to start, and attendance starts at all present', (tester) async {
    final o = await openInstructor(tester);
    expect(find.byKey(const Key('today-hero')), findsOneWidget);
    expect(find.textContaining('تبدأ بعد 19 دقيقة'), findsOneWidget);

    await tester.tap(find.byKey(const Key('hero-attendance')));
    await tester.pumpAndSettle();
    expect(find.text('حاضر 3'), findsOneWidget);
    expect(find.text('لم يُسجَّل بعد · يراه مؤطرو الفئة الآخرون بعد الحفظ'), findsOneWidget);

    await tester.tap(find.byKey(const Key('status-adam-absent')));
    await tester.tap(find.byKey(const Key('status-omar-late')));
    await tester.pump();
    expect(find.text('حاضر 1'), findsOneWidget);
    expect(find.text('غائب 1'), findsOneWidget);
    expect(find.text('متأخر 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save-attendance')));
    await tester.pumpAndSettle();
    expect(find.text('تم حفظ الحضور ✓'), findsOneWidget);
    expect(find.textContaining('سجّله أنت'), findsOneWidget);
    expect(o.repo.attendance['today/adam']!.status, AttendanceStatus.absent);
    expect(o.repo.attendance['today/youssef']!.status, AttendanceStatus.present);
  });

  testWidgets('a child whose parent reported the absence starts as excused, with the reason', (tester) async {
    final repo = seededInstructorRepo(me: me, today: today)
      ..childAbsences.add(
        ChildAbsenceReport(
          id: 'r1',
          sessionId: 'today',
          childId: 'adam',
          reportedBy: 'parent',
          reason: 'مريض',
          createdAt: DateTime(2027, 2, 5),
        ),
      );
    final o = await openInstructor(tester, repo: repo);
    await tester.tap(find.byKey(const Key('hero-attendance')));
    await tester.pumpAndSettle();
    expect(find.text('حاضر 2'), findsOneWidget);
    expect(find.text('معذور 1'), findsOneWidget);
    expect(find.text('أبلغ وليّ الأمر بالغياب: مريض'), findsOneWidget);

    await tester.tap(find.byKey(const Key('status-adam-present')));
    await tester.pump();
    expect(find.text('حاضر 3'), findsOneWidget, reason: 'staff can still change it');
    await tester.tap(find.byKey(const Key('status-adam-excused')));
    await tester.tap(find.byKey(const Key('save-attendance')));
    await tester.pumpAndSettle();
    expect(o.repo.attendance['today/adam']!.status, AttendanceStatus.excused);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await o.store.refresh();
    await tester.pumpAndSettle();
  });

  testWidgets('offline, the sheet is saved on the phone and sent when the connection is back', (tester) async {
    final o = await openInstructor(tester);
    o.repo.offline = true;
    await o.store.refresh();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('offline-banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('hero-attendance')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('status-adam-absent')));
    await tester.tap(find.byKey(const Key('save-attendance')));
    await tester.pumpAndSettle();
    expect(find.text('تم الحفظ على الهاتف ✓ سيُرسل عند عودة الاتصال.'), findsOneWidget);
    expect(find.textContaining('في انتظار الإرسال'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('في الانتظار'), findsOneWidget);
    expect(o.repo.attendance, isEmpty);

    o.repo.offline = false;
    await tester.tap(find.byKey(const Key('send-now')));
    await tester.pumpAndSettle();
    expect(find.text('أُرسل ✓'), findsOneWidget);
    expect(find.byKey(const Key('offline-banner')), findsNothing);
    expect(o.repo.attendance['today/adam']!.status, AttendanceStatus.absent);
  });

  testWidgets('the app opens offline from what is on the phone', (tester) async {
    await openInstructor(tester);
    await openInstructor(tester, fresh: false, offline: true);
    expect(find.byKey(const Key('offline-banner')), findsOneWidget);
    expect(find.byKey(const Key('today-hero')), findsOneWidget);
  });

  testWidgets('two absences in a row: the alert is followed up and closed with the reason', (tester) async {
    final o = await openInstructor(tester);
    await o.store.saveAttendance('last-week', {'adam': AttendanceStatus.absent});
    await o.store.saveAttendance('today', {'adam': AttendanceStatus.absent});
    await tester.pumpAndSettle();
    expect(find.text('آدم بنعلي · غياب حصتين'), findsOneWidget, reason: 'shown on Today');

    await tab(tester, 'التنبيهات');
    expect(find.text('30 يناير و 6 فبراير بدون عذر'), findsOneWidget);
    await tester.tap(find.text('تتبّع الآن'));
    await tester.pumpAndSettle();
    expect(find.text('ولي الأمر: كريم بنعلي'), findsOneWidget);

    await tester.tap(find.byKey(const Key('save-follow-up')));
    await tester.pumpAndSettle();
    expect(find.text('اكتب السبب الذي ذكره ولي الأمر'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('follow-up-reason')), 'مرض');
    await tester.tap(find.byKey(const Key('save-follow-up')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('closeAlert alert-1 مرض'));
    expect(find.text('لا توجد تنبيهات مفتوحة.'), findsOneWidget);
    expect(find.text('تم التواصل: مرض'), findsOneWidget);
  });

  testWidgets('no answer keeps the alert open, with try again', (tester) async {
    final o = await openInstructor(tester);
    await o.store.saveAttendance('last-week', {'adam': AttendanceStatus.absent});
    await o.store.saveAttendance('today', {'adam': AttendanceStatus.absent});
    await tab(tester, 'التنبيهات');
    await tester.tap(find.text('تتبّع الآن'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('outcome-no-answer')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-follow-up')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('logAttempt alert-1'));
    expect(find.text('حاول مرة أخرى'), findsOneWidget);
  });

  testWidgets('instructors see their sessions and take attendance, but do not plan them', (tester) async {
    await openInstructor(tester);
    await tab(tester, 'الحصص');
    expect(find.byKey(const Key('new-session')), findsNothing);
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('take-attendance')), findsOneWidget);
    expect(find.byKey(const Key('edit-session')), findsNothing);
    expect(find.byKey(const Key('cancel-session')), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tab(tester, 'فئاتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الحصص').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-session-for-group')), findsNothing);
  });

  testWidgets('the advisor plans the sessions of every group and leaves attendance to instructors', (tester) async {
    final repo = seededInstructorRepo(me: me, today: today);
    repo.groups.add(const Group(id: 'knights', name: 'فئة الفرسان', logoLetter: 'ف', logoColor: 2, instructorIds: ['hamza']));
    repo.sessions.add(
      Session(id: 'knights-today', groupId: 'knights', title: 'رياضة', date: today, start: 960, end: 1020, floor: 0),
    );
    final o = await openInstructor(tester, repo: repo, role: AppRole.advisor);
    expect(o.store.schedules, isTrue);
    await tab(tester, 'الحصص');
    expect(find.text('فئة الفرسان · رياضة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('new-plan')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-session')), findsOneWidget);
    expect(find.byKey(const Key('new-activity')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('take-attendance')), findsNothing);
    expect(find.byKey(const Key('edit-session')), findsOneWidget);
    expect(find.byKey(const Key('cancel-session')), findsOneWidget);
  });

  testWidgets('editing a weekly session asks this one or all upcoming', (tester) async {
    final o = await openInstructor(tester, role: AppRole.advisor);
    await tab(tester, 'الحصص');
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit-session')));
    await tester.pumpAndSettle();
    final form = find.descendant(of: find.byType(SessionFormScreen), matching: find.byType(Scrollable)).first;
    await tester.enterText(find.byKey(const Key('session-title')), 'حفظ سورة النبأ');
    await tester.pump();
    await tester.scrollUntilVisible(find.textContaining('لن يصل إشعار لأولياء الأمور'), 300, scrollable: form);
    expect(find.textContaining('تغيير موعد · آدم'), findsNothing, reason: 'a new title does not notify parents');
    await tester.scrollUntilVisible(find.byKey(const Key('save-session')), 300, scrollable: form);
    await tester.ensureVisible(find.byKey(const Key('save-session')));
    await tester.tap(find.byKey(const Key('save-session')));
    await tester.pumpAndSettle();
    expect(find.textContaining('اختر مؤطراً واحداً على الأقل'), findsWidgets, reason: 'an instructor must run it');
    expect(o.repo.calls, isNot(contains('updateSessions today upcoming')));
    await tester.scrollUntilVisible(find.byKey(const Key('instructor-sara')), -300, scrollable: form);
    await tester.tap(find.byKey(const Key('instructor-sara')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('session-remind')), 300, scrollable: form);
    await tester.tap(find.byKey(const Key('session-remind')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('save-session')), 300, scrollable: form);
    await tester.ensureVisible(find.byKey(const Key('save-session')));
    await tester.tap(find.byKey(const Key('save-session')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('scope-upcoming')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('updateSessions today upcoming'));
    final edited = o.repo.sessions.where((s) => s.title == 'حفظ سورة النبأ');
    expect(edited.map((s) => s.id), ['today', 'next-week']);
    expect(edited.map((s) => s.instructorIds), [
      ['sara'],
      ['sara'],
    ]);
    expect(edited.map((s) => s.remind), [true, true], reason: 'the 5-hour reminder is on');
    await tester.pumpAndSettle();
    expect(find.text('المؤطرون: سارة الإدريسي'), findsOneWidget);
  });

  testWidgets('تفاصيل النشاط is optional and can be plain text with no link', (tester) async {
    final o = await openInstructor(tester, role: AppRole.advisor);
    await tab(tester, 'الحصص');
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit-session')));
    await tester.pumpAndSettle();
    expect(find.text('تعديل النشاط'), findsOneWidget);
    final form = find.descendant(of: find.byType(SessionFormScreen), matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const Key('instructor-sara')), 300, scrollable: form);
    await tester.tap(find.byKey(const Key('instructor-sara')));
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(const Key('material-label')), 300, scrollable: form);
    expect(find.text('تفاصيل النشاط (اختياري)'), findsOneWidget);
    // Typed without a link and without pressing «إضافة»: kept on save.
    await tester.enterText(find.byKey(const Key('material-label')), 'مراجعة الآيات 1 إلى 10');
    await tester.scrollUntilVisible(find.byKey(const Key('save-session')), 300, scrollable: form);
    await tester.ensureVisible(find.byKey(const Key('save-session')));
    await tester.tap(find.byKey(const Key('save-session')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('scope-one')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('setMaterials today 1'));
    expect(find.text('حُفظ النشاط ✓'), findsOneWidget);
  });

  testWidgets('a session is cancelled with a reason', (tester) async {
    final o = await openInstructor(tester, role: AppRole.advisor);
    await tab(tester, 'الحصص');
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cancel-session')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('cancel-reason')), 'عطلة');
    await tester.tap(find.byKey(const Key('confirm-cancel')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('cancelSessions today one'));
    expect(find.text('ملغاة: عطلة'), findsOneWidget);
  });

  testWidgets('my groups shows the co-instructor and the attendance rate', (tester) async {
    final o = await openInstructor(tester);
    await o.store.saveAttendance('last-week', {'adam': AttendanceStatus.absent, 'omar': AttendanceStatus.present});
    await tab(tester, 'فئاتي');
    expect(find.textContaining('معك: سارة الإدريسي'), findsOneWidget);
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    expect(find.text('0%'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('a child in my group opens the child profile', (tester) async {
    await openInstructor(tester);
    await tab(tester, 'فئاتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('kid-adam')));
    await tester.pumpAndSettle();
    expect(find.text('ملف الطفل'), findsNothing);
    expect(find.text('الملاحظات مرئية لمؤطري الطفل والمشرفين فقط'), findsOneWidget);
  });

  testWidgets('an instructor not picked for a session sees it but does not take its attendance', (tester) async {
    final repo = seededInstructorRepo(me: me, today: today);
    final i = repo.sessions.indexWhere((s) => s.id == 'today');
    final t = repo.sessions[i];
    repo.sessions[i] = Session(
      id: t.id,
      groupId: t.groupId,
      title: t.title,
      date: t.date,
      start: t.start,
      end: t.end,
      floor: t.floor,
      instructorIds: const ['sara'],
    );
    await openInstructor(tester, repo: repo);
    expect(find.byKey(const Key('today-hero')), findsNothing);
    await tab(tester, 'الحصص');
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('take-attendance')), findsNothing);
    expect(find.byKey(const Key('not-your-session')), findsOneWidget);
    expect(find.byKey(const Key('add-observation')), findsNothing);
  });

  testWidgets('the instructor of a session writes an observation on it', (tester) async {
    final o = await openInstructor(tester);
    await tab(tester, 'الحصص');
    await tester.tap(find.text('فئة النجوم · حفظ سورة الملك'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('add-observation')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const Key('add-observation')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('observation-body')), 'الأطفال حفظوا نصف السورة');
    await tester.pump();
    await tester.tap(find.byKey(const Key('save-observation')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('addObservation today الأطفال حفظوا نصف السورة'));
    expect(find.text('الأطفال حفظوا نصف السورة'), findsOneWidget);
  });

  testWidgets('a category supervisor plans their group\'s sessions and reads the observations', (tester) async {
    final repo = seededInstructorRepo(me: 'someone-else', today: today);
    repo.groups[0] = repo.groups[0].withInstructors(['sara'], supervisors: [me]);
    repo.observations.add(
      SessionObservation(
        id: 'o1',
        sessionId: 'last-week',
        authorId: 'sara',
        authorName: 'سارة الإدريسي',
        body: 'يوسف يحتاج متابعة في الحفظ',
        createdAt: today.subtract(const Duration(days: 6)),
      ),
    );
    repo.staffPhones['sara'] = '+212611223344';
    repo.absences.add(
      InstructorAbsence(
        id: 'ab1',
        sessionId: 'next-week',
        personId: 'sara',
        reason: 'موعد طبي',
        createdAt: today,
      ),
    );
    await openInstructor(tester, repo: repo, role: AppRole.supervisor);
    expect(find.byKey(const Key('new-plan')), findsNothing, reason: 'planned from فئتي, under الحصص');
    await tab(tester, 'الملاحظات');
    expect(find.text('يوسف يحتاج متابعة في الحفظ'), findsOneWidget);
    await tester.tap(find.text('يوسف يحتاج متابعة في الحفظ'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('edit-session')), findsOneWidget);
    expect(find.byKey(const Key('take-attendance')), findsNothing);
    expect(find.byKey(const Key('add-observation')), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tab(tester, 'فئتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-session-for-group')), findsNothing, reason: 'not under الأطفال');
    await tester.tap(find.text('الحصص'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-session-for-group')), findsOneWidget);
    await tester.tap(find.text('المؤطرون'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-session-for-group')), findsNothing, reason: 'not under المؤطرون');
    expect(find.byKey(const Key('instructor-work-sara')), findsOneWidget);
    expect(find.text('غياب قادم 1'), findsOneWidget);

    await tester.tap(find.byKey(const Key('instructor-work-sara')));
    await tester.pumpAndSettle();
    expect(find.text('سارة الإدريسي'), findsOneWidget);
    expect(find.byKey(const Key('instructor-phone')), findsOneWidget);
    expect(find.byKey(const Key('call-instructor')), findsOneWidget);
    // Only her absences are listed: next week's, with its reason.
    expect(find.byKey(const Key('presence-last-week')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('presence-next-week')), matching: find.text('غائب')),
        findsOneWidget);
    expect(find.textContaining('موعد طبي'), findsOneWidget);
  });

  testWidgets('a category supervisor deletes a session, or it and the coming ones', (tester) async {
    final repo = seededInstructorRepo(me: 'someone-else', today: today);
    repo.groups[0] = repo.groups[0].withInstructors(['sara'], supervisors: [me]);
    await openInstructor(tester, repo: repo, role: AppRole.supervisor);
    await tab(tester, 'فئتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الحصص'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('group-week-label')), findsOneWidget, reason: 'one week at a time');
    await tester.tap(find.byKey(const Key('group-previous-week')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SessionCard), matching: find.textContaining('مراجعة الحفظ')).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('delete-session')), 200);
    await tester.tap(find.byKey(const Key('delete-session')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete-session')));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('deleteSessions last-week one'));
    expect(repo.sessions.map((s) => s.id), isNot(contains('last-week')));
    expect(find.byKey(const Key('delete-session')), findsNothing, reason: 'back on the group');

    final today0 = repo.sessions.firstWhere((s) => s.id == 'today');
    await tester.tap(find.byKey(const Key('group-next-week')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SessionCard), matching: find.textContaining(today0.title)).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('delete-session')), 200);
    await tester.tap(find.byKey(const Key('delete-session')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('وكل القادمة'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm-delete-session')));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('deleteSessions today upcoming'));
    expect(repo.sessions.where((s) => s.seriesId == 'weekly'), isEmpty);
  });

  testWidgets('an instructor cannot delete a session', (tester) async {
    await openInstructor(tester);
    await tab(tester, 'الحصص');
    await tester.tap(find.textContaining('حفظ سورة الملك').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-session')), findsNothing);
  });

  testWidgets('an instructor reports an absence on a coming session, and takes it back', (tester) async {
    final o = await openInstructor(tester);
    await tab(tester, 'الحصص');
    await tester.tap(find.textContaining('حفظ سورة الملك').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-absence')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('confirm-absence'))).onPressed, isNull,
        reason: 'a reason is needed');
    await tester.enterText(find.byKey(const Key('absence-reason')), 'موعد طبي');
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm-absence')));
    await tester.pumpAndSettle();
    expect(o.repo.calls, contains('reportAbsence today موعد طبي'));
    expect(find.byKey(const Key('my-absence')), findsOneWidget);
    expect(find.byKey(const Key('report-absence')), findsNothing);

    await tester.tap(find.byKey(const Key('withdraw-absence')));
    await tester.pumpAndSettle();
    expect(o.repo.absences, isEmpty);
    expect(find.byKey(const Key('report-absence')), findsOneWidget);
  });

  testWidgets('a category supervisor records an instructor absent from a past session without a reason, and removes it',
      (tester) async {
    final repo = seededInstructorRepo(me: 'someone-else', today: today);
    repo.groups[0] = repo.groups[0].withInstructors(['sara'], supervisors: [me]);
    await openInstructor(tester, repo: repo, role: AppRole.supervisor);
    await tab(tester, 'فئتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الحصص'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('group-previous-week')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(SessionCard), matching: find.textContaining('مراجعة الحفظ')).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('record-instructor-absence')), 200);
    await tester.tap(find.byKey(const Key('record-instructor-absence')));
    await tester.pumpAndSettle();
    expect(find.text('سارة الإدريسي'), findsOneWidget, reason: 'the only instructor is picked already');
    await tester.tap(find.byKey(const Key('confirm-instructor-absence')));
    await tester.pumpAndSettle();
    expect(repo.calls, contains('recordInstructorAbsence last-week sara -'));
    expect(find.text('بلا سبب · سجّله مشرف الفئة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('record-instructor-absence')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('no-instructor-to-mark')), findsOneWidget, reason: 'nobody left to mark');
    await tester.tap(find.text('حسناً'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('remove-absence-sara')));
    await tester.pumpAndSettle();
    expect(repo.absences, isEmpty);
    expect(find.byKey(const Key('record-instructor-absence')), findsOneWidget);
  });

  testWidgets('an instructor sees an absence the supervisor recorded and cannot take it back', (tester) async {
    final repo = seededInstructorRepo(me: me, today: today);
    repo.absences.add(InstructorAbsence(
      id: 'x1',
      sessionId: 'today',
      personId: me,
      reason: 'لم يحضر',
      createdAt: today,
      reportedBy: 'nadia',
    ));
    await openInstructor(tester, repo: repo);
    await tab(tester, 'الحصص');
    await tester.tap(find.textContaining('حفظ سورة الملك').first);
    await tester.pumpAndSettle();
    expect(find.text('سجّل مشرف الفئة غيابك عن هذه الحصة'), findsOneWidget);
    expect(find.byKey(const Key('withdraw-absence')), findsNothing);
    expect(find.byKey(const Key('record-instructor-absence')), findsNothing);
  });

  testWidgets('مواعيدي lists the month of sessions without an absence button; absences go through الحصص', (tester) async {
    await openInstructor(tester);
    expect(find.byKey(const Key('month-label')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('appointment-today')), 200);
    expect(find.byKey(const Key('absent-today')), findsNothing);
    expect(find.text('غياب'), findsNothing);
  });

  testWidgets('a category supervisor picks a child and writes to the parents', (tester) async {
    final repo = seededInstructorRepo(me: 'someone-else', today: today);
    repo.groups[0] = repo.groups[0].withInstructors(['sara'], supervisors: [me]);
    final messages = FakeMessagesRepository(me: me, myName: 'ياسين');
    await openInstructor(tester, repo: repo, role: AppRole.supervisor, messages: messages);
    await tab(tester, 'أولياء الأمور');
    await tester.tap(find.byKey(const Key('channel-child-adam')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('channel-body')), 'آدم حفظ السورة كاملة');
    await tester.pump();
    await tester.tap(find.byKey(const Key('channel-send')));
    await tester.pumpAndSettle();
    expect(messages.calls, ['post adam آدم حفظ السورة كاملة']);
    expect(find.text('آدم حفظ السورة كاملة'), findsOneWidget);
    expect(find.byKey(const Key('like-m0')), findsNothing, reason: 'the supervisor does not like their own');
  });

  testWidgets('a category supervisor gives homework from a template and sees who did it', (tester) async {
    final repo = seededInstructorRepo(me: 'someone-else', today: today);
    repo.groups[0] = repo.groups[0].withInstructors(['sara'], supervisors: [me]);
    final homework = FakeHomeworkRepository();
    await openInstructor(tester, repo: repo, role: AppRole.supervisor, homework: homework);
    await tab(tester, 'فئتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الواجبات'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-homework')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('template-reading')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('homework-field-book')), findsOneWidget);
    expect(find.byKey(const Key('homework-field-surah')), findsNothing);
    await tester.enterText(find.byKey(const Key('homework-field-book')), 'رياض الصالحين');
    await tester.enterText(find.byKey(const Key('homework-field-from')), '12');
    await tester.enterText(find.byKey(const Key('homework-field-to')), '20');
    await tester.scrollUntilVisible(find.byKey(const Key('save-homework')), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const Key('save-homework')));
    await tester.pumpAndSettle();
    expect(homework.calls, isEmpty, reason: 'no due date yet');
    expect(find.text('اختر موعد التسليم'), findsOneWidget);

    await tester.tap(find.byKey(const Key('homework-due')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('date-day-2027-2-10')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('picker-done')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أطفال محددون'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('homework-pick-omar')), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const Key('homework-pick-omar')));
    await tester.scrollUntilVisible(find.byKey(const Key('save-homework')), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const Key('save-homework')));
    await tester.pumpAndSettle();
    expect(homework.calls, ['create reading omar']);
    expect(homework.items.single.dueDate, DateTime(2027, 2, 10));
    expect(find.text('قراءة مقطع من رياض الصالحين من الصفحة 12 إلى الصفحة 20'), findsOneWidget);
    expect(find.text('طفل واحد · تم 0 · لم يتم 0 · لم يُحدَّد 1'), findsOneWidget);

    // A parent marks it done; the supervisor sees it on the child's row.
    await homework.mark('h0', 'omar', true);
    await tester.tap(find.byKey(const Key('homework-h0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('homework-child-omar')), findsOneWidget);
    expect(find.byKey(const Key('homework-child-adam')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('homework-child-omar')), matching: find.text('تم')), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-homework')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete-homework')));
    await tester.pumpAndSettle();
    expect(homework.items, isEmpty);
    expect(find.textContaining('لم تُكلَّف هذه الفئة'), findsOneWidget);
  });

  testWidgets('an instructor fills in معلوماتي; name and فئة come from the account', (tester) async {
    final info = FakeInstructorInfoRepository();
    await openInstructor(tester, instructorInfo: info);
    await tab(tester, 'معلوماتي');
    expect(find.descendant(of: find.byKey(const Key('info-name')), matching: find.text('ياسين')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('info-group')), matching: find.text('فئة النجوم')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('info-year')), '2021');
    await tester.enterText(find.byKey(const Key('info-work')), 'طالب هندسة');
    await tester.enterText(find.byKey(const Key('info-council')), 'مجلس الشباب');
    await tester.enterText(find.byKey(const Key('info-interests')), 'المسرح');
    await tester.enterText(find.byKey(const Key('info-needs')), 'التنشيط التربوي');
    await tester.ensureVisible(find.byKey(const Key('save-my-info')));
    await tester.tap(find.byKey(const Key('save-my-info')));
    await tester.pumpAndSettle();
    expect(find.text('حُفظت معلوماتك ✓'), findsOneWidget);
    final saved = info.rows[me]!;
    expect(saved.joinedYear, 2021);
    expect(saved.workField, 'طالب هندسة');
    expect(saved.trainingNeeds, 'التنشيط التربوي');
  });

  testWidgets('a year in the future is refused in معلوماتي', (tester) async {
    final info = FakeInstructorInfoRepository();
    await openInstructor(tester, instructorInfo: info);
    await tab(tester, 'معلوماتي');
    await tester.enterText(find.byKey(const Key('info-year')), '2999');
    await tester.ensureVisible(find.byKey(const Key('save-my-info')));
    await tester.tap(find.byKey(const Key('save-my-info')));
    await tester.pumpAndSettle();
    expect(find.text('اكتب سنة صحيحة، مثال: 2021'), findsOneWidget);
    expect(info.rows, isEmpty);
  });

  testWidgets('the category supervisor reads an instructor\'s معلوماتي under المؤطرون', (tester) async {
    final repo = seededInstructorRepo(me: 'someone-else', today: today);
    repo.groups[0] = repo.groups[0].withInstructors(['sara'], supervisors: [me]);
    final info = FakeInstructorInfoRepository()
      ..rows['sara'] = const InstructorInfo(personId: 'sara', joinedYear: 2019, workField: 'أستاذة', trainingNeeds: 'الإسعافات الأولية');
    await openInstructor(tester, repo: repo, role: AppRole.supervisor, instructorInfo: info);
    await tab(tester, 'فئتي');
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المؤطرون'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('instructor-work-sara')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('instructor-info')), findsOneWidget);
    expect(find.text('2019'), findsOneWidget);
    expect(find.text('أستاذة'), findsOneWidget);
    expect(find.text('الإسعافات الأولية'), findsOneWidget);
  });
}
