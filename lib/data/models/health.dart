/// What the user sees on a card: one of three states, always shown as icon
/// and text, never colour alone.
enum Health {
  down,
  warn,
  ok;

  /// Sort key: problems first.
  int get rank => index;

  bool get isProblem => this != ok;

  static Health worst(Iterable<Health> all) =>
      all.fold(ok, (a, b) => b.rank < a.rank ? b : a);
}
