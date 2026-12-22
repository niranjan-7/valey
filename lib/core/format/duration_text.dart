/// A wait time written for people: "2 d 4 h", "1 h 05 min", "12 min 07 s", "30 s".
/// Rounds up, so a countdown never claims less time than remains.
String formatWait(Duration d) {
  final totalSeconds = d.inMilliseconds <= 0 ? 0 : (d.inMilliseconds + 999) ~/ 1000;
  final days = totalSeconds ~/ 86400;
  final hours = (totalSeconds % 86400) ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;

  String two(int n) => n.toString().padLeft(2, '0');
  if (days > 0) return '$days d $hours h';
  if (hours > 0) return '$hours h ${two(minutes)} min';
  if (minutes > 0) return '$minutes min ${two(seconds)} s';
  return '${seconds < 1 ? 1 : seconds} s';
}

/// How long ago [then] was, for status lines: "just now", "5 min ago",
/// "2 h ago", "3 days ago", or the date after a couple of weeks.
String formatAgo(DateTime then, DateTime now) {
  final d = now.difference(then);
  if (d.isNegative || d.inSeconds < 45) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes < 1 ? 1 : d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  if (d.inDays < 14) return d.inDays == 1 ? 'yesterday' : '${d.inDays} days ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final l = then.toLocal();
  return '${l.day} ${months[l.month - 1]} ${l.year}';
}
