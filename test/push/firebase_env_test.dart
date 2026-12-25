import 'package:flutter_test/flutter_test.dart';

import '../../tool/firebase_env.dart';

Map<String, dynamic> servicesJson(String package) => {
  'project_info': {
    'project_number': '123456789012',
    'project_id': 'aveska-contoh',
    'storage_bucket': 'aveska-contoh.appspot.com',
  },
  'client': [
    {
      'client_info': {
        'mobilesdk_app_id': '1:123456789012:android:abc123',
        'android_client_info': {'package_name': package},
      },
      'api_key': [
        {'current_key': 'AIza-CONTOH'},
      ],
    },
  ],
  'configuration_version': '1',
};

void main() {
  test('reads the four values for id.aveska.app', () {
    expect(firebaseEnv(servicesJson('id.aveska.app')), {
      'FIREBASE_API_KEY': 'AIza-CONTOH',
      'FIREBASE_APP_ID': '1:123456789012:android:abc123',
      'FIREBASE_SENDER_ID': '123456789012',
      'FIREBASE_PROJECT_ID': 'aveska-contoh',
    });
  });

  test('rejects a file for another app', () {
    expect(
      () => firebaseEnv(servicesJson('com.example.other')),
      throwsFormatException,
    );
  });

  test('rejects a file without an API key', () {
    final json = servicesJson('id.aveska.app');
    ((json['client'] as List).first as Map)['api_key'] = <Object>[];
    expect(() => firebaseEnv(json), throwsFormatException);
  });
}
