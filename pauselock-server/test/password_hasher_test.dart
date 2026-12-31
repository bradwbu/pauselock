import 'package:pauselock_server/src/services/password_hasher.dart';
import 'package:test/test.dart';

void main() {
  group('PasswordHasher', () {
    final hasher = PasswordHasher(memoryKiB: 1024);

    test('Argon2 hashes are salted and verify the correct password', () async {
      final first = await hasher.hash('correct horse battery staple');
      final second = await hasher.hash('correct horse battery staple');

      expect(first, startsWith(r'argon2id-v1$m=1024,t=2,p=1,l=32$'));
      expect(first, isNot(second));
      expect(first, isNot(contains('correct horse')));
      expect(
          await hasher.verify('correct horse battery staple', first), isTrue);
      expect(await hasher.verify('incorrect password', first), isFalse);
    });

    test('legacy SHA-256 remains verifiable for migration', () {
      final legacy = PasswordHasher.legacySha256('old-password');
      expect(PasswordHasher.isLegacySha256(legacy), isTrue);
      expect(PasswordHasher.verifyLegacySha256('old-password', legacy), isTrue);
      expect(PasswordHasher.verifyLegacySha256('wrong', legacy), isFalse);
    });

    test('malformed and excessive-cost hashes fail safely', () async {
      expect(await hasher.verify('password', 'not-a-hash'), isFalse);
      expect(await hasher.verify('password', 'argon2id-v1\$bad\$salt\$hash'),
          isFalse);
      final excessive = 'argon2id-v1\$m=999999999,t=99,p=99,l=32\$'
          'AAAAAAAAAAAAAAAAAAAAAA==\$AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
      expect(await hasher.verify('password', excessive), isFalse);
    });
  });
}
