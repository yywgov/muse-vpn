import 'package:dio/dio.dart';
import 'package:grpc/grpc.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';

typedef PresentableError = ({String type, String? message});

mixin Failure {
  ({String type, String? message}) present(Translations t);
}

/// failures that are not expected to happen but depending on [error] type might not be relevant (eg network errors)
mixin UnexpectedFailure {
  Object? get error;
  StackTrace? get stackTrace;
}

/// failures that are expected to happen and should be handled by the app
/// and should be logged, eg missing permissions
mixin ExpectedMeasuredFailure {}

/// failures ignored by analytics service etc.
mixin ExpectedFailure {}

extension ErrorPresenter on Translations {
  /// 穿云 1.35.2：所有呈现给用户的错误都经过中文映射层（logic/error_text.dart）；英文原文放进正文末尾的「原文」。
  PresentableError errorToPair(Object error) {
    final p = _errorToPair(error);
    final c = museChinesePair(p);
    if (c.raw.isEmpty) return (type: c.type, message: c.message);
    return (type: c.type, message: [?c.message, '原文：${c.raw}'].join('\n\n'));
  }

  PresentableError _errorToPair(Object error) => switch (error) {
    GrpcError(message: final nestedErr?) => _errorToPair(nestedErr),
    UnexpectedFailure(error: final nestedErr?) => _errorToPair(nestedErr),
    Failure() => error.present(this),
    DioException() => error.present(this),
    _ => () {
      final e = museErrorText(error);
      return (type: e.title, message: e.unknown ? e.raw : e.hint);
    }(),
  };

  PresentableError presentError(Object error, {String? action}) {
    final pair = errorToPair(error);
    if (action == null) return pair;
    return (type: action, message: pair.type + (pair.message == null ? "" : "\n${pair.message!}"));
  }

  String presentShortError(Object error, {String? action}) {
    final pair = errorToPair(error);
    if (action == null) return pair.type;
    return "$action: ${pair.type}";
  }
}

extension DioExceptionPresenter on DioException {
  PresentableError present(Translations t) => switch (type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => (type: t.errors.connection.timeout, message: null),
    DioExceptionType.badCertificate => (type: t.errors.connection.badCertificate, message: message),
    DioExceptionType.badResponse => (type: t.errors.connection.badResponse, message: message),
    DioExceptionType.connectionError => (type: t.errors.connection.connectionError, message: message),
    _ => (type: t.errors.connection.unexpected, message: message),
  };
}
