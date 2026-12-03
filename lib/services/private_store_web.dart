import 'dart:convert';
import 'dart:js_interop';

@JS('ghostThreadDatabase.key')
external JSPromise<JSString> _key(JSBoolean exists);

@JS('ghostThreadDatabase.lock')
external JSPromise<JSAny?> _lock(JSFunction task);

Future<String?> privateDirectory({required bool background}) async => null;

Future<List<int>> hiveKey({required bool exists}) async =>
    base64Url.decode((await _key(exists.toJS).toDart).toDart);

Future<T> withStoreLock<T>(
  String? directory,
  Future<T> Function() action,
) async {
  late T result;
  Object? failure;
  StackTrace? trace;
  Future<JSAny?> run() async {
    try {
      result = await action();
    } on Object catch (error, stack) {
      failure = error;
      trace = stack;
    }
    return null;
  }

  await _lock((() => run().toJS).toJS).toDart;
  if (failure case final error?) Error.throwWithStackTrace(error, trace!);
  return result;
}
