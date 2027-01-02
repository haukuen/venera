import 'package:flutter_test/flutter_test.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/network/app_dio.dart';

void main() {
  setUp(() {
    Log.clear();
  });

  test('request logs mask sensitive headers and data fields by default', () {
    final options = RequestOptions(
      path: 'https://example.invalid/login',
      method: 'POST',
      headers: {
        'Cookie': 'session=secret-cookie',
        'Authorization': 'Bearer secret-token',
        'X-Custom': 'visible-header',
      },
      data: {
        'username': 'user',
        'password': 'secret-password',
        'token': 'secret-field',
      },
    );

    MyLogInterceptor().onRequest(options, RequestInterceptorHandler());

    final content = Log.logs.last.content;
    expect(content, isNot(contains('secret-cookie')));
    expect(content, isNot(contains('secret-token')));
    expect(content, isNot(contains('secret-password')));
    expect(content, isNot(contains('secret-field')));
    expect(content, contains('visible-header'));
    expect(content, contains('username'));
  });

  test('response logs never include cookie headers', () {
    final options = RequestOptions(path: 'https://example.invalid/');
    final response = Response<dynamic>(
      requestOptions: options,
      statusCode: 200,
      headers: Headers.fromMap({
        'set-cookie': ['sid=secret-set-cookie'],
        'cookie': ['session=secret-cookie'],
        'x-visible': ['visible-value'],
      }),
      data: 'ok',
    );

    MyLogInterceptor().onResponse(response, ResponseInterceptorHandler());

    final content = Log.logs.last.content;
    expect(content, isNot(contains('secret-set-cookie')));
    expect(content, isNot(contains('secret-cookie')));
    expect(content, contains('visible-value'));
  });
}
