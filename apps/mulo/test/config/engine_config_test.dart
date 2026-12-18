import 'package:flutter_test/flutter_test.dart';
import 'package:mule/config/engine_config.dart';

void main() {
  test(
    'the secrets key does not change: changing it regenerates the secrets',
    () {
      // A desktop daemon already configured with the old secrets would refuse
      // the login (CLAUDE.md, *Persistence*). It lived in the repository, when
      // the key was the repository's: now the app chooses it, and the test came
      // with it.

      expect(engineConfig.secretsKey, 'mule.desktop_engine_secrets');
    },
  );
}
