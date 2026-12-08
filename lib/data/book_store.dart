import 'package:flutter/foundation.dart';

import '../domain/book.dart';
import 'book_repository.dart';

/// Holds the one book the app is showing and writes every change straight to
/// the phone.
///
/// Every rule lives in [Book]; this class only decides when to save and where
/// ids and timestamps come from.
class BookStore extends ChangeNotifier {
  BookStore(this._repository, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now,
      _book = _repository.load() {
    _saveError = _repository.loadError;
  }

  final BookRepository _repository;
  final DateTime Function() _clock;

  Book _book;
  Book get book => _book;

  bool get isPersistent => _repository.isPersistent;

  /// Set when the last write could not be stored, so the UI can say so instead
  /// of pretending the change is safe.
  String? _saveError;
  String? get saveError => _saveError;

  int _sequence = 0;

  /// Ids only have to be unique inside one phone's book, so the clock plus a
  /// counter is enough.
  String newId(String prefix) {
    _sequence++;
    final stamp = _clock().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  DateTime now() => _clock();

  /// Applies one change. Returns null on success, or the reason the book
  /// refused it — the caller shows that to the clerk, and nothing is saved.
  Future<String?> apply(Book Function(Book book) change) async {
    final Book next;
    try {
      next = change(_book);
    } on BookException catch (e) {
      return e.message;
    }
    _book = next;
    notifyListeners();
    final ok = await _repository.save(next);
    final error = ok ? null : 'This phone would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
    return null;
  }

  /// Empties the book on this phone. There is no copy anywhere else, so the
  /// caller must confirm first.
  Future<void> deleteEverything() async {
    await _repository.clear();
    _book = Book.empty;
    _saveError = null;
    notifyListeners();
  }
}
