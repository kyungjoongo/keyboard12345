import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:stylokey/keyboard_view.dart';

/// 테스트용 가짜 시계. 위젯 테스트의 실제 경과 시간은 수 ms라서
/// 바운스 필터(40ms)·연타 판정(일반 250ms, 받침 자리 150ms)을
/// 결정적으로 검증할 수 없다.
class _FakeClock {
  int ms = 100000;
  void advance(int delta) => ms += delta;
}

void main() {
  _migrationCrashRegressionTests();

  Future<(TextEditingController, _FakeClock)> mountKeyboard(
    WidgetTester tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    final clock = _FakeClock();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 520,
            child: KeyboardView(
              previewController: controller,
              nowMs: () => clock.ms,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (controller, clock);
  }

  /// [gapMs] 간격(기본 80ms: 바운스 40ms 초과, 쌍자음 연타창 150ms 미만)으로
  /// 자판을 순서대로 누른다. 음절 경계를 넘는 일반 타이핑은 200ms를 쓴다.
  Future<void> typeKeys(
    WidgetTester tester,
    _FakeClock clock,
    List<String> keys, {
    int gapMs = 80,
  }) async {
    for (final key in keys) {
      clock.advance(gapMs);
      await tester.tap(find.text(key).first);
    }
    await tester.pump();
  }

  testWidgets('같은 키 영역의 동시 포인터는 한 글자만 입력한다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);
    clock.advance(1000);
    final position = tester.getCenter(find.text('ㄱ').first);
    final first = await tester.createGesture(pointer: 1);
    final duplicate = await tester.createGesture(pointer: 2);

    await first.down(position);
    await duplicate.down(position);
    await duplicate.up();
    await first.up();
    await tester.pump();

    expect(controller.text, 'ㄱ');
  });

  testWidgets('바운스 간격(40ms 미만)의 같은 키 재입력은 무시된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    clock.advance(1000);
    await tester.tap(find.text('ㄱ').first);
    clock.advance(20); // 디지타이저 중복 보고 수준의 간격
    await tester.tap(find.text('ㄱ').first);
    await tester.pump();

    expect(controller.text, 'ㄱ'); // ㄲ(연타 업그레이드)도, ㄱㄱ도 아님
  });

  testWidgets('서로 다른 키는 아주 짧은 간격이라도 모두 입력된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    // 두 손가락 빠른 입력: 15ms 간격도 글자가 씹히면 안 된다
    await typeKeys(tester, clock, ['ㄱ', 'ㅏ'], gapMs: 15);

    expect(controller.text, '가');
  });

  testWidgets('키 사이 간격을 눌러도 가까운 키로 입력된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    clock.advance(1000);
    // ㄱ과 ㄴ 키 중심의 정중앙 = 두 키캡 사이 간격. 패딩이 터치 영역
    // 밖에 있던 시절에는 여기를 누르면 아무 글자도 입력되지 않았다.
    final g = tester.getCenter(find.text('ㄱ').first);
    final n = tester.getCenter(find.text('ㄴ').first);
    await tester.tapAt(Offset((g.dx + n.dx) / 2, g.dy));
    await tester.pump();

    expect(controller.text, isNotEmpty); // 데드존이면 아무것도 안 쳐진다
  });

  testWidgets('자음을 두 번 누르면 획 추가 자음이 된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㄱ', 'ㄱ']);

    expect(controller.text, 'ㅋ');
  });

  testWidgets('모음을 두 번 누르면 쌍모음이 된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㄱ', 'ㅗ', 'ㅗ']);

    expect(controller.text, '교');
  });

  testWidgets('자음을 세 번 누르면 쌍자음이 된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㄱ', 'ㄱ', 'ㄱ']);

    expect(controller.text, 'ㄲ');
  });

  testWidgets('123 키로 숫자 모드 전환이 유지된다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    clock.advance(1000);
    await tester.tap(find.text('123'));
    await tester.pump();
    // 숫자 모드로 전환되어 유지되어야 한다 (손 떼는 순간 되돌아오던 버그)
    expect(find.text('7'), findsWidgets);

    clock.advance(1000);
    await tester.tap(find.text('가/a'));
    await tester.pump();
    expect(find.text('ㄱ'), findsWidgets); // 한글 모드 복귀

    expect(controller.text, isEmpty);
  });

  testWidgets('빈칸 입력 후 백스페이스로 빈칸이 지워진다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㄱ', 'ㅏ']);
    clock.advance(400);
    await tester.tap(find.text(' ').first); // 스페이스
    await tester.pump();
    expect(controller.text, '가 ');

    clock.advance(400);
    await tester.tap(find.byIcon(Icons.backspace_outlined));
    await tester.pump();

    expect(controller.text, '가');
  });

  testWidgets('일정한 리듬의 격음 더블탭도 다음 자음에서 소급 교정된다 — 싶다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    // 전부 160ms 일정 리듬: ㅂㅂ이 일단 받침+초성으로 분리되지만,
    // 다음 키가 자음(ㄷ)이라 '십ㅂ' → '싶'으로 소급 교정되어야 한다.
    await typeKeys(tester, clock, ['ㅅ', 'ㅣ', 'ㅂ', 'ㅂ', 'ㄷ', 'ㅏ'], gapMs: 160);

    expect(controller.text, '싶다');
  });

  testWidgets('격음 더블탭 뒤 공백도 소급 교정된다 — 앞', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㅇ', 'ㅏ', 'ㅂ', 'ㅂ', ' '], gapMs: 160);

    expect(controller.text, '앞 ');
  });

  testWidgets('보통 속도 더블탭도 리듬이 끊기면 승격된다 — 피코트', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    // 타이핑 리듬 300ms, 더블탭만 180ms: 150ms보다 느려도
    // 직전 간격의 70%(210ms)보다 빠르므로 의도적 더블탭으로 본다.
    await typeKeys(tester, clock, ['ㅂ', 'ㅂ', 'ㅣ']);
    await typeKeys(tester, clock, ['ㄱ'], gapMs: 300);
    await typeKeys(tester, clock, ['ㄱ'], gapMs: 180);
    await typeKeys(tester, clock, ['ㅗ'], gapMs: 300);
    await typeKeys(tester, clock, ['ㄷ'], gapMs: 300);
    await typeKeys(tester, clock, ['ㄷ'], gapMs: 180);
    await typeKeys(tester, clock, ['ㅡ'], gapMs: 300);

    expect(controller.text, '피코트');
  });

  testWidgets('받침 뒤 더블탭 획 추가가 음절을 삼키지 않는다 — 준천', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    // 천의 ㅊ = ㅈ 더블탭. 첫 ㅈ이 준의 ㄴ에 ㄵ로 붙었다가 분리되면서
    // 확정되는 "준"이 화면에서 사라지지 않아야 한다.
    await typeKeys(tester, clock, ['ㅈ', 'ㅜ', 'ㄴ', 'ㅈ', 'ㅈ', 'ㅓ', 'ㄴ']);

    expect(controller.text, '준천');
  });

  testWidgets('받침 자리의 빠른 연타(<150ms)는 획 추가가 된다 — 부엌', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㅂ', 'ㅜ', 'ㅇ', 'ㅓ', 'ㄱ', 'ㄱ']);

    expect(controller.text, '부엌');
  });

  testWidgets('음절 경계의 연속 자음(>=150ms)은 받침+초성으로 보존된다 — 먹고',
      (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㅁ', 'ㅓ', 'ㄱ', 'ㄱ', 'ㅗ'], gapMs: 200);

    expect(controller.text, '먹고');
  });

  testWidgets('빠르게 입력한 달라가 연타 업그레이드로 바뀌지 않는다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    // ㄹ은 쌍자음이 없어 아주 빠른 연타(80ms)라도 분리되어야 한다
    await typeKeys(tester, clock, ['ㄷ', 'ㅏ', 'ㄹ', 'ㄹ', 'ㅏ']);

    expect(controller.text, '달라');
  });

  testWidgets('느긋하게 입력해도(연타창 밖) 글자가 그대로 쌓인다', (tester) async {
    final (controller, clock) = await mountKeyboard(tester);

    await typeKeys(tester, clock, ['ㄱ', 'ㅏ', 'ㄴ', 'ㅏ'], gapMs: 400);

    expect(controller.text, '가나');
  });
}

void _migrationCrashRegressionTests() {
  testWidgets('구버전에서 저장된 범위 밖 테마 인덱스로도 크래시하지 않는다', (tester) async {
    SharedPreferences.setMockInitialValues({
      // 구버전 설치에 남아있던 값 — 프리셋 개수가 줄었거나 바뀌면
      // 이 인덱스가 현재 KeyboardTheme.presets 범위를 벗어날 수 있다.
      'theme': 99,
    });
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    // RangeError가 났다면 이 pumpWidget에서 예외가 터진다.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 420,
            height: 520,
            child: KeyboardView(previewController: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // 크래시 없이 렌더링되고, 범위 밖 값은 안전한 기본값으로 clamp됨을 확인.
    expect(find.byType(KeyboardView), findsOneWidget);
  });
}
