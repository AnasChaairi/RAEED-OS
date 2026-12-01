import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:raeed_os/app.dart';
import 'package:raeed_os/auth/app_session.dart';
import 'package:raeed_os/roles/app_role.dart';
import 'package:raeed_os/setup/groups_screen.dart' show pickGroupLogo;
import 'package:raeed_os/setup/models.dart';
import 'package:raeed_os/instructor/instructor_store.dart';
import 'package:raeed_os/setup/setup_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_auth.dart';
import 'fake_instructor.dart';
import 'fake_setup.dart';
import 'fake_stage4.dart';

/// Signs in as an advisor on a tall phone and opens the given tab.
Future<FakeSetupRepository> openAdvisor(
  WidgetTester tester, {
  String tab = 'الإعدادات',
  Future<void> Function(FakeSetupRepository repo)? seed,
}) async {
  tester.view.physicalSize = const Size(1170, 2600);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final auth = FakeAuthRepository(
    accounts: {'212691015402': FakeAccount(fullName: 'أنس', password: 'secret-pass', roles: {AppRole.advisor})},
    signedInAs: '212691015402',
  );
  final repo = FakeSetupRepository()
    ..addPerson('212691015402', 'أنس', '0691015402', {AppRole.advisor})
    ..addPerson('yassine', 'ياسين الإدريسي', '0611111111', {AppRole.instructor});
  await seed?.call(repo);
  final prefs = await SharedPreferences.getInstance();
  final session = AppSession(auth, prefs);
  final extra = stage4(prefs);
  await tester.pumpWidget(RaeedApp(
    session: session,
    setup: SetupStore(repo),
    instructor: InstructorStore(FakeInstructorRepository(), prefs, retryEvery: null),
    parent: extra.parent,
    stats: extra.stats,
    profiles: extra.profiles,
    push: extra.push,
  ));
  await session.start();
  await tester.pumpAndSettle();
  // الفئات is no longer a tab: it opens from الإعدادات.
  await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab == 'الفئات' ? 'الإعدادات' : tab)));
  await tester.pumpAndSettle();
  if (tab == 'الفئات') {
    await tester.tap(find.byKey(const Key('setup-groups')));
    await tester.pumpAndSettle();
  }
  return repo;
}

const stars = GroupDraft(name: 'فئة النجوم', logoLetter: 'ن', logoColor: 1);

void main() {
  testWidgets('the setup tab lists the four areas and warns before the season is set', (tester) async {
    await openAdvisor(tester);
    expect(find.text('الفئات'), findsWidgets);
    expect(find.text('المؤطرون والمشرفون'), findsOneWidget);
    expect(find.text('الأطفال وأولياء الأمور'), findsOneWidget);
    expect(find.text('الموسم والفصول'), findsOneWidget);
    expect(find.text('لم يُسجَّل الموسم وفصوله بعد.'), findsOneWidget);
  });

  testWidgets('a new group gets a suggested logo letter and its instructor', (tester) async {
    final repo = await openAdvisor(tester, tab: 'الفئات');
    await tester.tap(find.byKey(const Key('new-group')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-name')), 'فئة النجوم');
    await tester.pump();
    expect(find.widgetWithText(TextFormField, 'ن'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('age-min')), '8');
    await tester.enterText(find.byKey(const Key('age-max')), '10');
    await tester.tap(find.widgetWithText(FilterChip, 'ياسين الإدريسي').first);
    await tester.scrollUntilVisible(find.byKey(const Key('save-group')), 300, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('save-group')));
    await tester.pumpAndSettle();

    final group = repo.groups.values.single;
    expect(group.logoLetter, 'ن');
    expect(group.instructorIds, ['yassine']);
    expect(find.text('فئة النجوم'), findsOneWidget);
    expect(find.textContaining('من 8 إلى 10 سنوات'), findsOneWidget);
    expect(find.text('المؤطرون: ياسين الإدريسي'), findsOneWidget);
  });

  testWidgets('a duplicate group name is explained', (tester) async {
    await openAdvisor(tester, tab: 'الفئات', seed: (r) => r.saveGroup(stars));
    await tester.tap(find.byKey(const Key('new-group')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('group-name')), 'فئة النجوم');
    await tester.scrollUntilVisible(find.byKey(const Key('save-group')), 300, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('save-group')));
    await tester.pumpAndSettle();
    expect(find.textContaining('يوجد اسم مطابق'), findsOneWidget);
  });

  testWidgets('a new instructor gets a temporary password to hand over', (tester) async {
    final repo = await openAdvisor(tester);
    await tester.tap(find.byKey(const Key('setup-staff')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-staff')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-instructor')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('staff-name')), 'سارة الإدريسي');
    await tester.enterText(find.byKey(const Key('staff-phone')), '06 22 22 22 22');
    await tester.tap(find.byKey(const Key('save-staff')));
    await tester.pumpAndSettle();
    expect(find.text('اختر الجنس'), findsOneWidget);

    await tester.tap(find.byKey(const Key('gender-female')));
    await tester.tap(find.byKey(const Key('save-staff')));
    await tester.pumpAndSettle();

    expect(find.text('كلمات المرور المؤقتة'), findsOneWidget);
    expect(find.byKey(const Key('password-+212622222222')), findsOneWidget);
    await tester.tap(find.byKey(const Key('passwords-done')));
    await tester.pumpAndSettle();
    expect(find.text('سارة الإدريسي'), findsOneWidget);
    expect(repo.people.values.singleWhere((p) => p.fullName == 'سارة الإدريسي').gender, Gender.female);
  });

  testWidgets('مشرفو الفئات get their own section with the فئة they supervise', (tester) async {
    await openAdvisor(tester, seed: (r) async {
      final id = await r.saveGroup(stars);
      await r.saveGroup(const GroupDraft(name: 'فئة الأشبال', logoLetter: 'ش', logoColor: 2));
      r.addPerson('nadia', 'نادية', '0633333333', {AppRole.instructor});
      await r.setGroupSupervisors(id, ['nadia']);
    });
    await tester.tap(find.byKey(const Key('setup-staff')));
    await tester.pumpAndSettle();

    expect(find.text('مشرفو الفئات (1)'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('supervisor-nadia')), matching: find.text('يشرف على: فئة النجوم')), findsOneWidget);
    expect(find.text('المؤطرون (1)'), findsOneWidget);
    expect(find.text('فئات بلا مشرف: فئة الأشبال'), findsOneWidget);

    await tester.tap(find.byKey(const Key('new-staff')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-supervisor')));
    await tester.pumpAndSettle();
    expect(find.text('مشرف فئة جديد'), findsOneWidget);
    expect(find.byKey(const Key('staff-supervised-groups')), findsOneWidget);
  });

  testWidgets('a new child with a new parent: password shown, child listed under the group', (tester) async {
    final repo = await openAdvisor(tester, tab: 'الأطفال', seed: (r) => r.saveGroup(stars));
    await tester.tap(find.byKey(const Key('new-child')));
    await tester.pumpAndSettle();

    // No parent phone: refused before anything is sent.
    await tester.enterText(find.byKey(const Key('child-name')), 'آدم بنعلي');
    await tester.tap(find.byKey(const Key('save-child')));
    await tester.pumpAndSettle();
    expect(find.text('اكتب رقم الهاتف'), findsOneWidget);
    expect(find.text('اختر الجنس'), findsOneWidget);
    expect(repo.children, isEmpty);

    await tester.tap(find.byKey(const Key('gender-male')));

    await tester.tap(find.byKey(const Key('child-group')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('فئة النجوم').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('parent-name-0')), 'كريم بنعلي');
    await tester.enterText(find.byKey(const Key('parent-phone-0')), '0612345678');
    await tester.tap(find.byKey(const Key('consent')));
    await tester.tap(find.byKey(const Key('save-child')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('password-+212612345678')), findsOneWidget);
    await tester.tap(find.byKey(const Key('passwords-done')));
    await tester.pumpAndSettle();

    final child = repo.children.values.single;
    expect(child.consentRecordedAt, isNotNull);
    expect(child.gender, Gender.male);
    expect(find.text('فئة النجوم · 1'), findsOneWidget);
    expect(find.text('آدم بنعلي'), findsOneWidget);
    expect(find.text('ولي الأمر: كريم بنعلي'), findsOneWidget);
  });

  testWidgets('typing the number of someone registered links the child to them', (tester) async {
    final repo = await openAdvisor(tester, tab: 'الأطفال');
    await tester.tap(find.byKey(const Key('new-child')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('child-name')), 'سلمى');
    await tester.tap(find.byKey(const Key('gender-female')));
    await tester.enterText(find.byKey(const Key('parent-phone-0')), '0611111111');
    await tester.pump();
    expect(find.textContaining('مسجّل باسم ياسين الإدريسي'), findsOneWidget);
    await tester.tap(find.byKey(const Key('save-child')));
    await tester.pumpAndSettle();

    expect(find.text('كلمات المرور المؤقتة'), findsNothing);
    expect(repo.children.values.single.parentIds, ['yassine']);
    expect(repo.calls.where((c) => c.startsWith('createAccount')), isEmpty);
  });

  testWidgets('a brother is linked to the parent his sister already has', (tester) async {
    final repo = await openAdvisor(
      tester,
      tab: 'الأطفال',
      seed: (r) async {
        r.addPerson('karim', 'كريم بنعلي', '0612345678', {AppRole.parent});
        r.addPerson('nadia', 'نادية العلوي', '0698765432', {AppRole.parent});
        final id = await r.saveChild(fullName: 'سلمى بنعلي', gender: Gender.female, recordConsent: true);
        await r.setChildParents(id, ['karim']);
      },
    );
    await tester.tap(find.byKey(const Key('new-child')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('child-name')), 'آدم بنعلي');
    await tester.tap(find.byKey(const Key('gender-male')));

    await tester.tap(find.byKey(const Key('pick-parent')));
    await tester.pumpAndSettle();
    expect(find.text('نادية العلوي'), findsOneWidget);
    // Searching by the sister's name finds her father.
    await tester.enterText(find.byKey(const Key('parent-search')), 'سلمى');
    await tester.pumpAndSettle();
    expect(find.text('نادية العلوي'), findsNothing);
    expect(find.textContaining('أبناؤه: سلمى بنعلي'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-parent-karim')));
    await tester.pumpAndSettle();

    // The empty new-parent form gave way to the chosen parent.
    expect(find.byKey(const Key('parent-phone-0')), findsNothing);
    expect(find.text('كريم بنعلي'), findsOneWidget);
    await tester.tap(find.byKey(const Key('consent')));
    await tester.tap(find.byKey(const Key('save-child')));
    await tester.pumpAndSettle();

    expect(find.text('كلمات المرور المؤقتة'), findsNothing);
    final adam = repo.children.values.singleWhere((c) => c.fullName == 'آدم بنعلي');
    expect(adam.parentIds, ['karim']);
    expect(repo.calls.where((c) => c.startsWith('createAccount')), isEmpty);
  });

  testWidgets('a group logo is uploaded, then removed', (tester) async {
    final picked = Uint8List.fromList(List.filled(2000, 7));
    pickGroupLogo = () async => picked;
    addTearDown(() => pickGroupLogo = () async => null);
    final repo = await openAdvisor(tester, tab: 'الفئات', seed: (r) => r.saveGroup(stars));
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('remove-logo')), findsNothing);
    await tester.tap(find.byKey(const Key('pick-logo')));
    await tester.pumpAndSettle();
    expect(find.text('تغيير الصورة'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('save-group')), 300, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('save-group')));
    await tester.pumpAndSettle();

    final path = repo.groups.values.single.logoPath;
    expect(path, isNotNull);
    expect(repo.logos[path], picked);

    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('remove-logo')));
    await tester.pump();
    expect(find.text('رفع صورة الشعار'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('save-group')), 300, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('save-group')));
    await tester.pumpAndSettle();
    expect(repo.groups.values.single.logoPath, isNull);
    expect(repo.logos, isEmpty);
  });

  testWidgets('the season shows on the setup tab and its own screen', (tester) async {
    await openAdvisor(
      tester,
      seed: (r) => r.saveSeason(name: 'موسم 2026–2027', startsOn: DateTime(2026, 9, 1), endsOn: DateTime(2027, 6, 30)),
    );
    expect(find.text('موسم 2026–2027'), findsOneWidget);
    await tester.tap(find.byKey(const Key('setup-seasons')));
    await tester.pumpAndSettle();
    expect(find.text('موسم 2026–2027'), findsOneWidget);
    expect(find.text('لا توجد فصول بعد.'), findsOneWidget);
  });

  testWidgets('a parent\'s mistyped name and phone are fixed from the child\'s file', (tester) async {
    final repo = await openAdvisor(
      tester,
      seed: (r) async {
        r.addPerson('karim', 'كريم بنعل', '0612345670', {AppRole.parent});
        final salma = await r.saveChild(fullName: 'سلمى بنعلي', gender: Gender.female, recordConsent: true);
        await r.setChildParents(salma, ['karim']);
      },
    );
    await tester.tap(find.byKey(const Key('setup-children')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سلمى بنعلي'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('parent-menu-karim')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعديل الاسم أو الهاتف'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('edit-parent-name')), 'كريم بنعلي');
    await tester.enterText(find.byKey(const Key('edit-parent-phone')), '0612345678');
    await tester.tap(find.byKey(const Key('save-parent')));
    await tester.pumpAndSettle();

    expect(repo.people['karim']!.fullName, 'كريم بنعلي');
    expect(repo.calls, contains('setPhone karim 0612345678'));
    expect(find.text('حُفظت معلومات ولي الأمر ✓'), findsOneWidget);
    expect(find.text('كريم بنعلي'), findsOneWidget);
  });

  testWidgets('only the name changed: the phone is left alone', (tester) async {
    final repo = await openAdvisor(
      tester,
      seed: (r) async {
        r.addPerson('karim', 'كريم بنعل', '0612345678', {AppRole.parent});
        final salma = await r.saveChild(fullName: 'سلمى بنعلي', gender: Gender.female, recordConsent: true);
        await r.setChildParents(salma, ['karim']);
      },
    );
    await tester.tap(find.byKey(const Key('setup-children')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سلمى بنعلي'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('parent-menu-karim')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعديل الاسم أو الهاتف'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('edit-parent-name')), 'كريم بنعلي');
    await tester.tap(find.byKey(const Key('save-parent')));
    await tester.pumpAndSettle();

    expect(repo.people['karim']!.fullName, 'كريم بنعلي');
    expect(repo.calls.where((c) => c.startsWith('setPhone')), isEmpty);
  });

  testWidgets('deleting a child asks about the parents, and keeps a sibling\'s parent', (tester) async {
    final repo = await openAdvisor(
      tester,
      seed: (r) async {
        r.addPerson('karim', 'كريم بنعلي', '0612345678', {AppRole.parent});
        r.addPerson('nadia', 'نادية العلوي', '0698765432', {AppRole.parent});
        final salma = await r.saveChild(fullName: 'سلمى بنعلي', gender: Gender.female, recordConsent: true);
        await r.setChildParents(salma, ['karim', 'nadia']);
        final adam = await r.saveChild(fullName: 'آدم بنعلي', gender: Gender.male, recordConsent: true);
        await r.setChildParents(adam, ['karim']);
      },
    );
    await tester.tap(find.byKey(const Key('setup-children')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('سلمى بنعلي'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('delete-child')), 300, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('delete-child')));
    await tester.pumpAndSettle();

    expect(find.text('حذف حسابات أولياء الأمور أيضاً'), findsOneWidget);
    expect(find.textContaining('يبقى حساب كريم بنعلي'), findsOneWidget);
    await tester.tap(find.byKey(const Key('delete-child-parents')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('confirm-delete')));
    await tester.pumpAndSettle();

    expect(repo.children.values.map((c) => c.fullName), ['آدم بنعلي']);
    expect(repo.people.containsKey('nadia'), isFalse);
    expect(repo.people.containsKey('karim'), isTrue);
    expect(find.text('سلمى بنعلي'), findsNothing);
  });

  testWidgets('deleting a group says what goes with it', (tester) async {
    final repo = await openAdvisor(tester, tab: 'الفئات', seed: (r) async {
      await r.saveGroup(stars);
      r.groupCounts[r.groups.keys.single] = (sessions: 12, attendance: 140, children: 9);
    });
    await tester.tap(find.text('فئة النجوم'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('delete-group')), 300, scrollable: find.descendant(of: find.byType(Form), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('delete-group')));
    await tester.pumpAndSettle();
    expect(find.textContaining('12 من الأنشطة و140 من سجلات الحضور'), findsOneWidget);
    expect(find.textContaining('أطفالها (9)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm-delete')));
    await tester.pumpAndSettle();
    expect(repo.groups, isEmpty);
  });
}
