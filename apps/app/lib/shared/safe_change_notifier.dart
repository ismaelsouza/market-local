import 'package:flutter/foundation.dart';

import 'api_http_client.dart';

mixin SafeChangeNotifier on ChangeNotifier {
  bool _disposed = false;

  bool get isDisposed => _disposed;

  void safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

mixin BusyStateMixin on SafeChangeNotifier {
  bool _isBusy = false;
  String? _errorMessage;
  String? _statusMessage;

  bool get isBusy => _isBusy;
  String? get errorMessage => _errorMessage;
  String? get statusMessage => _statusMessage;

  @protected
  void setFeedback({String? error, String? status}) {
    _errorMessage = error;
    _statusMessage = status;
  }

  @protected
  void setError(String? error) {
    _errorMessage = error;
  }

  @protected
  void setStatus(String? status) {
    _statusMessage = status;
  }

  @protected
  void clearError() {
    _errorMessage = null;
  }

  @protected
  void clearStatus() {
    _statusMessage = null;
  }

  @protected
  Future<void> runBusy(
    Future<void> Function() action, {
    void Function(ApiException error)? onApiError,
    bool catchArgumentError = false,
  }) async {
    _isBusy = true;
    _errorMessage = null;
    _statusMessage = null;
    safeNotifyListeners();
    try {
      await action();
    } on ApiException catch (e) {
      onApiError?.call(e);
      _errorMessage = e.message;
    } on ArgumentError catch (e) {
      if (!catchArgumentError) rethrow;
      _errorMessage = '${e.message}';
    } finally {
      _isBusy = false;
      safeNotifyListeners();
    }
  }
}
