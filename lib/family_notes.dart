import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class FamilyNote {
  const FamilyNote({
    required this.id,
    required this.sender,
    required this.title,
    required this.body,
    required this.createdAt,
    this.read = false,
  });

  final String id, sender, title, body;
  final DateTime createdAt;
  final bool read;

  factory FamilyNote.decode(String row) {
    final data = jsonDecode(row) as Map<String, dynamic>;
    return FamilyNote(
      id: data['id'] as String,
      sender: data['sender'] as String,
      title: data['title'] as String,
      body: data['body'] as String,
      createdAt: DateTime.parse(data['createdAt'] as String).toLocal(),
      read: data['read'] as bool,
    );
  }

  String encode({bool? read}) => jsonEncode({
    'id': id,
    'sender': sender,
    'title': title,
    'body': body,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'read': read ?? this.read,
  });
}

class FamilyNotes {
  factory FamilyNotes(SharedPreferences prefs) =>
      _stores[prefs] ??= FamilyNotes._(prefs);
  FamilyNotes._(this.prefs);
  static final _stores = Expando<FamilyNotes>();
  final SharedPreferences prefs;
  static const _key = 'familyNotes.v1';
  Future<void> _pending = Future.value();

  List<FamilyNote> get notes =>
      (prefs.getStringList(_key) ?? const []).map(FamilyNote.decode).toList();
  int get unreadCount => notes.where((note) => !note.read).length;
  FamilyNote? get latestUnread => notes.where((note) => !note.read).firstOrNull;

  Future<void> _update(List<String> Function(List<FamilyNote>) change) {
    final write = _pending.then((_) async {
      final rows = change(notes);
      try {
        if (!await prefs.setStringList(_key, rows)) {
          throw StateError('Could not save family messages');
        }
      } catch (_) {
        await prefs.reload();
        rethrow;
      }
    });
    _pending = write.catchError((Object _) {});
    return write;
  }

  Future<void> addNote({
    required String sender,
    required String title,
    required String body,
  }) => _update((existing) {
    if ([sender, title, body].any((text) => text.trim().isEmpty)) {
      throw ArgumentError('All message fields are required');
    }
    final now = DateTime.now();
    var id = now.microsecondsSinceEpoch;
    while (existing.any((note) => note.id == id.toString())) {
      id++;
    }
    final note = FamilyNote(
      id: id.toString(),
      sender: sender.trim(),
      title: title.trim(),
      body: body.trim(),
      createdAt: now,
    );
    return [note.encode(), for (final old in existing) old.encode()];
  });

  Future<void> markRead(String id) => _update(
    (notes) => [
      for (final note in notes) note.encode(read: note.read || note.id == id),
    ],
  );
  Future<void> deleteNote(String id) => _update(
    (notes) => [
      for (final note in notes)
        if (note.id != id) note.encode(),
    ],
  );
  Future<void> clearAll() => _update((_) => []);
}
