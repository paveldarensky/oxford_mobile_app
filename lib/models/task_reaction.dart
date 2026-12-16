/// Реакции пользователя для одного задания.
class TaskReaction {
  const TaskReaction({this.saved = false, this.liked});

  final bool saved;

  /// true — лайк, false — дизлайк, null — реакция не выбрана.
  final bool? liked;
}
