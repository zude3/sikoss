import 'package:flutter/foundation.dart';

class AsyncViewModel<T> extends ChangeNotifier {
  AsyncViewModel({this.value});

  T? value;
  String? error;
  bool busy = false;
  bool _disposed = false;

  Future<bool> run(Future<T> Function() task) async {
    if (busy || _disposed) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      value = await task();
      return true;
    } catch (problem) {
      error = problem.toString();
      return false;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
