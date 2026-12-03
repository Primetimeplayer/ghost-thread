import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_thread/services/automation_service.dart';

void main() {
  test('deep links decode text and normalize comma-separated tags', () {
    final request = CaptureInput.fromUri(
      'ghostthread://capture?text=Coffee%20%26%20cake&tags=My%20Place%2Ccoffee%2Ccoffee',
    );
    expect(request?.text, 'Coffee & cake');
    expect(request?.tags, ['my-place', 'coffee']);
  });

  test('rejects duplicate parameters, foreign links and oversized inputs', () {
    expect(CaptureInput.fromUri('ghostthread://capture?text=x&text=y'), isNull);
    expect(CaptureInput.fromUri('https://capture?text=x'), isNull);
    expect(CaptureInput.fromUri('ghostthread://me@capture:42/?text=x'), isNull);
    expect(CaptureInput.fromText('x' * 4001), isNull);
  });

  test('normalizes lines and strips control characters from intake', () {
    expect(CaptureInput.fromText(' one\r\ntwo\u0000\u202e ')?.text, 'one\ntwo');
    expect(
      CaptureInput.fromMessage({'type': 'watch', 'value': '\u0000'}),
      isNull,
    );
  });
}
