import 'package:flutter_test/flutter_test.dart';
import 'package:stylokey/korean_composer.dart';

String compose(Iterable<String> keys) {
  final composer = KoreanComposer();
  for (final key in keys) {
    composer.input(key);
  }
  return composer.commitAll();
}

void main() {
  group('빠른 연속 한글 조합', () {
    test('주세요가 자모로 분리되지 않는다', () {
      expect(compose('ㅈㅜㅅㅔㅇㅛ'.split('')), '주세요');
    });

    test('같은 자음이 받침과 다음 초성으로 이어진다', () {
      expect(compose('ㅁㅓㄱㄱㅗ'.split('')), '먹고');
      expect(compose('ㅃㅏㄹㄹㅣ'.split('')), '빨리');
    });

    test('받침 뒤 모음은 다음 음절로 이동한다', () {
      expect(compose('ㅎㅏㄴㅡㄹ'.split('')), '하늘');
      expect(compose('ㄱㅏㅇㅇㅏㅈㅣ'.split('')), '강아지');
    });

    test('겹받침 다음 음절도 연속 조합한다', () {
      expect(compose('ㅇㅓㅂㅅㅇㅓ'.split('')), '없어');
      expect(compose('ㄱㅏㅂㅅㅇㅣ'.split('')), '값이');
    });

    test('긴 문장을 쉬지 않고 입력해도 글자 순서와 반복 자음이 보존된다', () {
      const keys = 'ㅇㅏㄴㄴㅕㅇㅎㅏㅅㅔㅇㅛㅂㅏㄴㄱㅏㅂㅅㅡㅂㄴㅣㄷㅏ';
      for (var i = 0; i < 100; i++) {
        expect(compose(keys.split('')), '안녕하세요반갑습니다');
      }
    });
  });
}
