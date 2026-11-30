import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raeed_os/advisor/stats_models.dart';
import 'package:raeed_os/app.dart';
import 'package:raeed_os/auth/app_session.dart';
import 'package:raeed_os/homework/homework.dart';
import 'package:raeed_os/instructor/instructor_store.dart';
import 'package:raeed_os/instructor/models.dart';
import 'package:raeed_os/messages/messages_repository.dart';
import 'package:raeed_os/profile/instructor_info.dart';
import 'package:raeed_os/profile/profile_repository.dart';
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

const anas = '212691015402';
// Saturday 20 February 2027, 18:00.
final now = DateTime(2027, 2, 20, 18);

StatsData seededStats() => StatsData(
  groups: const [
    Group(id: 'stars', name: 'فئة النجوم', logoLetter: 'ن', logoColor: 1, instructorIds: ['yassine', 'sara']),
    Group(id: 'knights', name: 'فئة الفرسان', logoLetter: 'ف', logoColor: 2, instructorIds: ['hamza']),
  ],
  staffNames: const {'yassine': 'ياسين', 'sara': 'سارة الإدريسي', 'hamza': 'حمزة'},
  instructorCount: 3,
  children: const [
    StatChild(id: 'adam', fullName: 'آدم بنعلي', groupId: 'stars'),
    StatChild(id: 'omar', fullName: 'عمر الفاسي', groupId: 'stars'),
    StatChild(id: 'reda', fullName: 'رضا العمراني', groupId: 'knights'),
  ],
  sessions: [
    StatSession(id: 'feb6', groupId: 'stars', date: DateTime(2027, 2, 6), end: 690),
    StatSession(id: 'feb20', groupId: 'stars', date: DateTime(2027, 2, 20), end: 690),
    StatSession(id: 'k-feb18', groupId: 'knights', date: DateTime(2027, 2, 18), end: 690),
    StatSession(id: 'k-feb20', groupId: 'knights', date: DateTime(2027, 2, 20), end: 690),
  ],
  marks: const [
    StatMark(sessionId: 'feb6', childId: 'adam', status: AttendanceStatus.present),
    StatMark(sessionId: 'feb6', childId: 'omar', status: AttendanceStatus.present),
    StatMark(sessionId: 'feb20', childId: 'adam', status: AttendanceStatus.absent),
    StatMark(sessionId: 'feb20', childId: 'omar', status: AttendanceStatus.late),
    StatMark(sessionId: 'k-feb20', childId: 'reda', status: AttendanceStatus.present),
  ],
  openAlertGroups: const ['stars'],
  termStart: DateTime(2027, 1, 5),
);

ChildProfile adamProfile() => ChildProfile(
  id: 'adam',
  fullName: 'آدم بنعلي',
  birthDate: DateTime(2017, 4, 9),
  stays: [
    GroupStay(groupName: 'فئة البراعم', from: DateTime(2024, 9, 15), to: DateTime(2026, 9, 1)),
    GroupStay(groupName: 'فئة النجوم', from: DateTime(2026, 9, 1)),
  ],
  parents: const [ParentContact(id: 'karim', fullName: 'كريم بنعلي', phone: '+212612345678')],
  marks: [
    ProfileMark(date: DateTime(2027, 1, 30), title: 'مراجعة', status: AttendanceStatus.present),
    ProfileMark(date: DateTime(2027, 2, 6), title: 'حفظ', status: AttendanceStatus.late),
    ProfileMark(date: DateTime(2027, 2, 13), title: 'حفظ', status: AttendanceStatus.absent),
    ProfileMark(date: DateTime(2027, 2, 20), title: 'حفظ', status: AttendanceStatus.absent),
  ],
  notes: [ChildNote(authorName: 'ياسين', body: 'متميز في التلاوة', createdAt: DateTime(2027, 1, 23))],
  alerts: [
    ProfileAlert(
      createdAt: DateTime(2027, 2, 20, 12),
      open: false,
      reason: 'سفر عائلي',
      closedAt: DateTime(2027, 2, 20, 16),
      closedByName: 'ياسين',
    ),
  ],
  termStart: DateTime(2027, 1, 5),
);

Future<FakeProfileRepository> openAdvisor(
  WidgetTester tester, {
  FakeStatsRepository? stats,
  StatsData? statsData,
  FakeSetupRepository? setup,
  MessagesRepository? messages,
  FakeHomeworkRepository? homework,
  FakeInstructorRepository? instructorRepo,
  FakeInstructorInfoRepository? instructorInfo,
}) async {
  tester.view.physicalSize = const Size(1170, 2600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final auth = FakeAuthRepository(
    accounts: {
      anas: FakeAccount(fullName: 'أنس', password: 'secret-pass', roles: {AppRole.advisor}),
    },
    signedInAs: anas,
  );
  final profiles = FakeProfileRepository()..profiles['adam'] = adamProfile();
  final extra = stage4(
    prefs,
    stats: (stats ?? FakeStatsRepository())..data = statsData ?? seededStats(),
    profiles: profiles,
    clock: () => now,
  );
  final session = AppSession(auth, prefs);
  await tester.pumpWidget(
    RaeedApp(
      session: session,
      setup: SetupStore((setup ?? FakeSetupRepository())..addPerson(anas, 'أنس', '0691015402', {AppRole.advisor})),
      instructor: InstructorStore(
        instructorRepo ?? FakeInstructorRepository(),
        prefs,
        retryEvery: null,
        clock: () => now,
      ),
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
  return profiles;
}

/// Scrolls the statistics until [key] is at the top of the list.
Future<void> reveal(WidgetTester tester, String key) async {
  await tester.scrollUntilVisible(find.byKey(Key(key)), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('statistics open on this month, with what needs attention', (tester) async {
    await openAdvisor(tester);
    expect(find.byKey(const Key('stats-rate')), findsOneWidget);
    // feb6 2/2, feb20 1/2, k-feb20 1/1.
    expect(tester.widget<Text>(find.byKey(const Key('stats-rate'))).data, '80%');
    await reveal(tester, 'attention-unrecorded');
    expect(find.descendant(of: find.byKey(const Key('attention-alerts')), matching: find.text('1')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('attention-unrecorded')), matching: find.text('1')),
      findsOneWidget,
      reason: 'k-feb18 has no attendance',
    );

    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('period-week')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('stats-rate'))).data, '67%');
  });

  testWidgets('a group shows its instructors and children, and a child opens the profile', (tester) async {
    final profiles = await openAdvisor(tester);
    await reveal(tester, 'stats-group-stars');
    await tester.tap(find.byKey(const Key('stats-group-stars')));
    await tester.pumpAndSettle();
    expect(find.text('ياسين، سارة الإدريسي'), findsOneWidget);
    expect(find.text('2 / 2'), findsNWidgets(2), reason: 'recorded of held, and completed of programmed');
    expect(find.descendant(of: find.byKey(const Key('stats-kid-adam')), matching: find.text('50%')), findsOneWidget);

    await tester.tap(find.byKey(const Key('stats-kid-adam')));
    await tester.pumpAndSettle();
    expect(find.text('فئة النجوم · 9 سنوات · منذ 2024'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('profile-rate'))).data, '50%');
    expect(find.text('تتبّع غياب · تم التواصل'), findsOneWidget);
    expect(find.text('سفر عائلي'), findsOneWidget);
    expect(find.text('متميز في التلاوة'), findsOneWidget);
    expect(find.text('الانتقال إلى فئة النجوم'), findsOneWidget);
    expect(find.text('من فئة البراعم'), findsOneWidget);

    await tester.tap(find.byKey(const Key('profile-add-note')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('profile-note')), 'يحتاج تشجيعاً');
    await tester.tap(find.byKey(const Key('save-profile-note')));
    await tester.pumpAndSettle();
    expect(profiles.added, ['يحتاج تشجيعاً']);
    expect(find.text('يحتاج تشجيعاً'), findsOneWidget);
  });

  testWidgets('the child profile shows the category supervisor and the parents talking, read only', (tester) async {
    final messages = FakeMessagesRepository(me: 'sup', myName: 'سارة');
    for (var i = 0; i < 4; i++) {
      messages.messages.add(
        ChildMessage(
          id: 'm$i',
          childId: i == 3 ? 'other' : 'adam',
          childName: 'آدم',
          authorId: 'sup',
          authorName: 'سارة',
          body: 'ملاحظة $i',
          createdAt: DateTime(2027, 2, 10 + i),
          replies: [
            if (i == 0)
              MessageReply(
                id: 'r0',
                authorId: 'dad',
                authorName: 'كريم',
                body: 'شكراً لك',
                createdAt: DateTime(2027, 2, 11),
              ),
          ],
          likedBy: i == 0 ? const {'dad': 'كريم'} : const {},
        ),
      );
    }
    // Four about adam, to see the «all» button.
    messages.messages.add(
      ChildMessage(
        id: 'm4',
        childId: 'adam',
        childName: 'آدم',
        authorId: 'sup',
        authorName: 'سارة',
        body: 'ملاحظة 4',
        createdAt: DateTime(2027, 2, 15),
      ),
    );
    await openAdvisor(tester, messages: messages);
    await reveal(tester, 'stats-group-stars');
    await tester.tap(find.byKey(const Key('stats-group-stars')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stats-kid-adam')));
    await tester.pumpAndSettle();

    expect(find.text('مراسلات مشرف الفئة مع أولياء الأمور'), findsOneWidget);
    expect(find.text('ملاحظة 4'), findsOneWidget);
    expect(find.text('ملاحظة 0'), findsNothing, reason: 'only the newest three until asked');
    expect(find.text('ملاحظة 3'), findsNothing, reason: 'another child');
    await tester.scrollUntilVisible(find.byKey(const Key('child-conversations-all')), 200);
    await tester.tap(find.byKey(const Key('child-conversations-all')));
    await tester.pumpAndSettle();
    expect(find.text('ملاحظة 0'), findsOneWidget);
    expect(find.text('شكراً لك'), findsOneWidget);
    expect(find.text('أعجب بها: كريم'), findsOneWidget);
    expect(find.byKey(const Key('like-m0')), findsNothing);
    expect(find.byType(TextField), findsNothing, reason: 'no reply field for the general supervisor');
    expect(find.byTooltip('حذف'), findsNothing);
    expect(messages.calls, isEmpty);
  });

  testWidgets('follow-up numbers open the names, and the monthly trend says where attendance goes', (tester) async {
    await openAdvisor(
      tester,
      statsData: StatsData(
        groups: seededStats().groups,
        staffNames: seededStats().staffNames,
        children: seededStats().children,
        seasonStart: DateTime(2027, 1, 1),
        sessions: [
          for (final d in [23, 30]) StatSession(id: 'jan$d', groupId: 'stars', date: DateTime(2027, 1, d), end: 690),
          for (final d in [6, 13, 20]) StatSession(id: 'feb$d', groupId: 'stars', date: DateTime(2027, 2, d), end: 690),
          StatSession(id: 'k-feb18', groupId: 'knights', date: DateTime(2027, 2, 18), end: 690),
        ],
        marks: [
          for (final d in [23, 30]) StatMark(sessionId: 'jan$d', childId: 'adam', status: AttendanceStatus.present),
          for (final d in [6, 13, 20]) ...[
            StatMark(sessionId: 'feb$d', childId: 'adam', status: AttendanceStatus.absent),
            StatMark(sessionId: 'feb$d', childId: 'omar', status: AttendanceStatus.late),
          ],
        ],
      ),
    );
    expect(find.text('في تراجع: -50 نقطة مقارنة بالشهر السابق'), findsOneWidget, reason: 'January 100%, February 50%');
    expect(find.byKey(const Key('monthly-picked')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('monthly-picked'))).data, 'فبراير 2027: 50% · 3 حصص');
    await tester.tap(find.byKey(const Key('month-2027-1')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('monthly-picked'))).data, 'يناير 2027: 100% · حصتان');

    await reveal(tester, 'attention-instructors');
    await tester.tap(find.byKey(const Key('attention-instructors')));
    await tester.pumpAndSettle();
    expect(find.text('حمزة'), findsOneWidget);
    expect(find.text('حصة واحدة'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.jumpTo(0);
    await tester.pumpAndSettle();

    await reveal(tester, 'attention-threshold');
    expect(find.descendant(of: find.byKey(const Key('attention-threshold')), matching: find.text('1')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const Key('attention-repeated-late')), matching: find.text('1')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('attention-repeated-absence')));
    await tester.pumpAndSettle();
    expect(find.text('فئة النجوم · غاب 3 مرات من 5 حصص'), findsOneWidget);
    await tester.tap(find.byKey(const Key('count-kid-adam')));
    await tester.pumpAndSettle();
    expect(find.text('فئة النجوم · 9 سنوات · منذ 2024'), findsOneWidget);
  });

  testWidgets('the pilot measures show against their targets for the chosen period', (tester) async {
    final stats = FakeStatsRepository()
      ..pilot = PilotMetrics(
        sessionsHeld: 20,
        recordedWithin24h: 19,
        recordedLate: 1,
        groups: const [(groupId: 'stars', held: 12, onTime: 12), (groupId: 'knights', held: 8, onTime: 7)],
        medianSheetSeconds: 215,
        sheetsTimed: 18,
        alertsDue: 4,
        alertsFollowedUp: 3,
        families: 10,
        familiesSignedIn: 8,
        advisors: [(name: 'أنس', weeksOpened: 3, lastOpened: DateTime(2027, 2, 20, 9))],
      );
    await openAdvisor(tester, stats: stats);
    expect(stats.views, 1, reason: 'opening the statistics is counted');
    await reveal(tester, 'open-pilot');
    await tester.tap(find.byKey(const Key('open-pilot')));
    await tester.pumpAndSettle();
    expect(stats.pilotAsked.single, (DateTime(2027, 2), now));
    expect(find.descendant(of: find.byKey(const Key('pilot-on-time')), matching: find.text('95%')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pilot-sheet-time')), matching: find.text('3:35')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pilot-follow-up')), matching: find.text('75%')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('pilot-families')), matching: find.text('80%')), findsOneWidget);
    expect(find.text('7 من 8'), findsOneWidget);
    expect(find.text('3 أسابيع'), findsOneWidget);
  });

  testWidgets('the advisor sees deletion requests in setup and deletes the account', (tester) async {
    final setup = FakeSetupRepository()
      ..addPerson('suad', 'سعاد العلوي', '0612345679', {AppRole.parent})
      ..deletionRequests.add((personId: 'suad', requestedAt: DateTime(2027, 2, 19)));
    await openAdvisor(tester, setup: setup);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('الإعدادات')));
    await tester.pumpAndSettle();
    expect(find.text('ولي أمر · طلب في 19/2/2027'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-account-suad')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('confirm-delete-account')));
    await tester.pumpAndSettle();
    expect(setup.calls, contains('deleteAccount suad'));
    expect(find.byKey(const Key('deletion-suad')), findsNothing);
  });

  testWidgets('the general supervisor reads every فئة\'s homework and each child\'s mark, without changing them', (
    tester,
  ) async {
    final homework = FakeHomeworkRepository(
      items: [
        Homework(
          id: 'h1',
          groupId: 'stars',
          template: HomeworkTemplate.research,
          fields: const {'topic': 'الماء'},
          dueDate: DateTime(2027, 2, 25),
          assignedBy: 'سارة الإدريسي',
          marks: {'omar': HomeworkMark(done: true, markedAt: DateTime(2027, 2, 19))},
        ),
      ],
    )..childGroups['adam'] = 'stars';
    await openAdvisor(
      tester,
      homework: homework,
      instructorRepo: seededInstructorRepo(me: 'nobody', today: DateTime(2027, 2, 20)),
    );
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('الإعدادات')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('setup-groups')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('all-homework')));
    await tester.pumpAndSettle();
    expect(find.text('إنجاز وتقديم بحث حول الماء'), findsOneWidget);
    expect(find.text('كلّف به: سارة الإدريسي'), findsOneWidget);
    expect(find.textContaining('تم 1 · لم يتم 0 · لم يُحدَّد 2'), findsOneWidget);
    await tester.tap(find.byKey(const Key('homework-h1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('edit-homework')), findsNothing);
    expect(find.byKey(const Key('delete-homework')), findsNothing);
    expect(
      find.descendant(of: find.byKey(const Key('homework-child-omar')), matching: find.text('تم')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: find.byKey(const Key('homework-child-adam')), matching: find.text('لم يُحدَّد')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('homework-child-mark-omar')));
    await tester.pumpAndSettle();
    expect(find.text('مسح'), findsNothing, reason: 'read only');
    expect(homework.calls, isEmpty);
  });

  testWidgets('a child\'s profile lists their homework and what was marked', (tester) async {
    final homework = FakeHomeworkRepository(
      items: [
        Homework(
          id: 'h1',
          groupId: 'stars',
          template: HomeworkTemplate.wird,
          fields: const {'amount': 'ثمن حزب'},
          dueDate: DateTime(2027, 2, 25),
          marks: {'adam': HomeworkMark(done: false, markedAt: DateTime(2027, 2, 19))},
        ),
      ],
    )..childGroups['adam'] = 'stars';
    await openAdvisor(tester, homework: homework);
    await reveal(tester, 'stats-group-stars');
    await tester.tap(find.byKey(const Key('stats-group-stars')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('stats-kid-adam')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('child-homework-h1')), 200);
    expect(find.text('ورد قرآني: ثمن حزب'), findsOneWidget);
    expect(find.text('تم 0 · لم يتم 1 · لم يُحدَّد 0'), findsOneWidget);
    expect(find.text('لم يتم · 19/2'), findsOneWidget);
  });

  testWidgets('the general supervisor finds every instructor\'s معلوماتي under المؤطرون', (tester) async {
    final setup = FakeSetupRepository()
      ..addPerson('sara', 'سارة الإدريسي', '0622222222', {AppRole.instructor})
      ..addPerson('omar', 'عمر', '0633333333', {AppRole.instructor});
    final info = FakeInstructorInfoRepository()
      ..rows['sara'] = const InstructorInfo(personId: 'sara', joinedYear: 2020, workField: 'طالبة طب', interests: 'القراءة');
    await openAdvisor(tester, setup: setup, instructorInfo: info);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('المؤطرون')));
    await tester.pumpAndSettle();
    expect(find.text('1 من 2 عبّأوا «معلوماتي».'), findsOneWidget);
    expect(find.text('لم يعبّئ معلوماته بعد'), findsOneWidget);
    await tester.tap(find.byKey(const Key('instructor-row-sara')));
    await tester.pumpAndSettle();
    expect(find.text('طالبة طب'), findsOneWidget);
    expect(find.text('القراءة'), findsOneWidget);
    expect(find.text('2020'), findsOneWidget);
  });
}
