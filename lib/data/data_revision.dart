import 'package:flutter/foundation.dart';

/// 数据被整体替换或批量导入后在这里 +1。
///
/// 首页这类一直挂在路由栈底、State 不销毁的页面监听它重新加载，
/// 否则恢复完回到首页看到的还是旧列表。`RestoreFlow` 负责在成功后自增。
final ValueNotifier<int> kDataRevision = ValueNotifier<int>(0);

/// 通知长驻页面：本机数据整体变了，请重新读取。
void bumpDataRevision() {
  kDataRevision.value++;
}
