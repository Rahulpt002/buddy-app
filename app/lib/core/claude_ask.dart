// Claude Code waiting on you (topic `claude.ask`, action `claude.answer`): permission prompts
// and questions that a Claude Code hook on the laptop sends here, so they can be answered from
// the phone. The laptop holds each one until the phone or the desk answers, or it expires.
//
// Pure helpers (payloads, countdown, wording) live here so they're easy to test; the Liquid UI
// is in ui/skins/liquid_claude_ask.dart.
import 'package:flutter/foundation.dart';

import 'proto/models.dart';

/// `claude.answer` for a permission prompt.
Map<String, dynamic> askPermissionAnswer(String id, {required bool allow}) => {'id': id, 'allow': allow};

/// `claude.answer` for a question card: [answers] maps each question to the chosen option
/// labels (several for multi-select); [other] maps a question to a typed reply instead.
Map<String, dynamic> askQuestionAnswer(String id, Map<String, List<String>> answers,
    {Map<String, String> other = const {}}) {
  final typed = {
    for (final e in other.entries)
      if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
  };
  return {
    'id': id,
    'answers': {
      for (final e in answers.entries)
        if (e.value.isNotEmpty && !typed.containsKey(e.key)) e.key: List<String>.of(e.value),
    },
    if (typed.isNotEmpty) 'other': typed,
  };
}

/// Is every question of [item] answered (an option picked or text typed)?
bool askComplete(ClaudeAskItem item, Map<String, List<String>> answers, Map<String, String> other) =>
    item.questions.every((q) => (answers[q.question]?.isNotEmpty ?? false) || (other[q.question]?.trim().isNotEmpty ?? false));

/// Time left before the laptop gives up waiting (0 when expired or unknown).
Duration askLeft(ClaudeAskItem item, DateTime now) {
  if (item.expiresAt.millisecondsSinceEpoch <= 0) return Duration.zero;
  final d = item.expiresAt.difference(now);
  return d.isNegative ? Duration.zero : d;
}

/// Fraction of the wait still left, 1 → 0 (for the countdown ring).
double askLeftFraction(ClaudeAskItem item, DateTime now) {
  final total = item.expiresAt.difference(item.createdAt).inMilliseconds;
  if (total <= 0) return 0;
  return (askLeft(item, now).inMilliseconds / total).clamp(0.0, 1.0);
}

/// "1:05" / "42 s".
String askLeftLabel(ClaudeAskItem item, DateTime now) {
  final s = askLeft(item, now).inSeconds;
  return s >= 60 ? '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}' : '$s s';
}

/// A card's heading when the laptop didn't send one.
String askTitle(ClaudeAskItem item) {
  if (item.title.isNotEmpty) return item.title;
  if (item.isQuestion) return 'Claude has a question';
  return switch (item.tool) {
    'Bash' => 'Run a command',
    'Edit' || 'MultiEdit' => 'Edit a file',
    'Write' => 'Write a file',
    'WebFetch' => 'Open a web page',
    'WebSearch' => 'Search the web',
    '' => 'Claude needs permission',
    final t => 'Use $t',
  };
}

/// The icon for a card (names from ui/icon_paths.dart).
String askIcon(ClaudeAskItem item) {
  if (item.isQuestion) return 'claude';
  return switch (item.tool) {
    'Bash' => 'terminal',
    'Edit' || 'MultiEdit' || 'Write' || 'NotebookEdit' => 'folder',
    'WebFetch' || 'WebSearch' => 'cloud',
    _ => 'lock',
  };
}

/// The banner's one line: "Run a command: flutter test", or "3 waiting".
String askBannerText(List<ClaudeAskItem> items) {
  if (items.isEmpty) return '';
  if (items.length > 1) return '${items.length} waiting';
  final i = items.first;
  final what = i.isQuestion
      ? (i.questions.isNotEmpty ? i.questions.first.question : askTitle(i))
      : (i.summary.isNotEmpty ? '${askTitle(i)}: ${i.summary.split('\n').first}' : askTitle(i));
  return what;
}

/// The card to bring into view on the Claude tab (set by tapping the banner).
final askFocus = ValueNotifier<String?>(null);
