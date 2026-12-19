/// ===================================================================
/// 存档模块（阶段 1 只有内存实现）
/// ===================================================================
///
/// 阶段 4 会新增 `PrefsProgressStore`（shared_preferences），
/// 结构保持一样：最高关卡、累计答对、金币、已解锁植物、错题本。
typedef Json = Map<String, dynamic>;

abstract class ProgressStore {
  Future<Json?> load();
  Future<void> save(Json data);
  Future<void> clear();
}

/// 内存实现：热重启即清空，仅用于阶段 1 联调
class InMemoryProgressStore implements ProgressStore {
  Json? _data;

  @override
  Future<Json?> load() async => _data;

  @override
  Future<void> save(Json data) async => _data = data;

  @override
  Future<void> clear() async => _data = null;
}
