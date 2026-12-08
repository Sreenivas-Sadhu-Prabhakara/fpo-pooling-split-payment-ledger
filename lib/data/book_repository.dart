import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/book.dart';

/// Reads and writes the whole book to the phone's own storage.
///
/// One JSON document under one key. A collection centre's season is a few
/// thousand lines at most, so there is nothing to gain from a database engine
/// and a lot to gain from a file a person could read with their own eyes.
///
/// There is no server and no sync. Nothing in this class opens a socket.
class BookRepository {
  BookRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a phone that would not hand over its storage. The app still runs and
  /// still adds up; it just cannot keep anything, and says so.
  BookRepository.unavailable() : _prefs = null;

  /// Versioned, so a future format change can migrate instead of guessing.
  static const String storageKey = 'fpo_pool_ledger.book.v1';

  final SharedPreferences? _prefs;

  bool get isPersistent => _prefs != null;

  /// Opens the stored book. A missing document is an empty book. A document
  /// that will not parse is reported through [loadError] and kept untouched
  /// under a backup key, so one bad write never silently wipes a season.
  Book load() {
    loadError = null;
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return Book.empty;
    try {
      return Book.fromJson(jsonDecode(raw));
    } on FormatException catch (e) {
      loadError =
          'The saved book could not be read (${e.message}). '
          'A copy was kept aside; the app has started a new book.';
      _prefs?.setString('$storageKey.unreadable', raw);
      return Book.empty;
    }
  }

  String? loadError;

  /// Writes the book. Returns false if the platform refused to store it.
  Future<bool> save(Book book) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.setString(storageKey, jsonEncode(book.toJson()));
  }

  Future<bool> clear() async => await _prefs?.remove(storageKey) ?? true;
}
