import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/book_repository.dart';
import 'data/book_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the phone will not give the app its storage, the book still opens and
  // still adds up — it just cannot be kept, and the home screen says so.
  BookRepository repository;
  try {
    repository = BookRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = BookRepository.unavailable();
  }

  runApp(FpoPoolApp(store: BookStore(repository)));
}

class FpoPoolApp extends StatefulWidget {
  const FpoPoolApp({required this.store, super.key});

  final BookStore store;

  @override
  State<FpoPoolApp> createState() => _FpoPoolAppState();
}

class _FpoPoolAppState extends State<FpoPoolApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BookScope(
      notifier: widget.store,
      child: MaterialApp(
        title: 'FPO Pool Ledger',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}
