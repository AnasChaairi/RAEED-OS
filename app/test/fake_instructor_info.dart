import 'package:raeed_os/profile/instructor_info.dart';

/// «معلوماتي» kept in memory. The caller is [me]; everyone reads every row.
class FakeInstructorInfoRepository implements InstructorInfoRepository {
  FakeInstructorInfoRepository({this.now});

  final DateTime? now;
  final rows = <String, InstructorInfo>{};

  @override
  Future<Map<String, InstructorInfo>> loadAll() async => {...rows};

  @override
  Future<InstructorInfo?> load(String personId) async => rows[personId];

  @override
  Future<InstructorInfo> save(InstructorInfo info) async {
    final saved = InstructorInfo.fromJson({
      ...info.toJson(),
      'updated_at': (now ?? DateTime(2027, 2, 6)).toUtc().toIso8601String(),
    });
    return rows[info.personId] = saved;
  }
}
