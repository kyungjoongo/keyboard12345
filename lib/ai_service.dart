import 'dart:convert';
import 'package:http/http.dart' as http;

/// 교정 결과. [ok]가 false면 [error]에 사용자에게 보여줄 사유가 담긴다.
class CorrectionResult {
  final bool ok;
  final String text;
  final String? error;
  const CorrectionResult.success(this.text) : ok = true, error = null;
  const CorrectionResult.fail(this.error) : ok = false, text = '';
}

class AiService {
  // 기본 경로: 서버 교정 함수. OpenAI 키를 서버에만 두므로 APK 에 키를 넣지 않아도
  // 설치 즉시 교정이 동작한다. (키를 APK 에 박으면 디컴파일로 유출되어 계정 요금이
  // 남용될 수 있다.)
  static const String _serverUrl =
      'https://us-central1-nano-banana22222.cloudfunctions.net/correctKoreanText';

  // 선택: 사용자가 설정에서 본인 OpenAI 키를 넣으면 서버 대신 직접 호출한다.
  static const String _envKey = String.fromEnvironment('OPENAI_API_KEY');
  static const String _openaiUrl = 'https://api.openai.com/v1/chat/completions';

  static const String _systemPrompt =
      '너는 국어 맞춤법 및 오타 교정 전문가야. 입력된 한국어 문장에서 오타와 맞춤법 실수를 찾아내어 자연스럽게 교정해줘. 문장의 뜻·말투·줄바꿈은 그대로 유지하고, 다른 설명 없이 오직 교정된 결과 문장만 보내줘.';

  DateTime? _lastWarmUp;

  /// 서버 함수를 미리 깨운다. 콜드스타트가 10초 넘게 걸리므로 키보드가 올라올 때
  /// 한 번 찔러 두면 버튼을 누를 때는 1초 안팎에 끝난다. 5분에 한 번만 보낸다.
  void warmUp() {
    final now = DateTime.now();
    if (_lastWarmUp != null && now.difference(_lastWarmUp!) < const Duration(minutes: 5)) return;
    _lastWarmUp = now;
    final req = http.Request('OPTIONS', Uri.parse(_serverUrl));
    req.send().timeout(const Duration(seconds: 20)).then((r) => r.stream.drain()).catchError((_) {});
  }

  /// 한국어 문장 [input]을 교정한다.
  /// [apiKey]가 있으면 본인 키로 OpenAI 직접 호출, 없으면 서버 함수 사용.
  Future<CorrectionResult> correctTypo(String input, {String apiKey = ''}) async {
    if (input.trim().isEmpty) return CorrectionResult.success(input);
    final key = apiKey.trim().isNotEmpty ? apiKey.trim() : _envKey;
    if (key.isNotEmpty) {
      return _correctWithOpenAI(input, key);
    }
    return _correctWithServer(input);
  }

  /// 서버 교정 함수 호출(키 불필요).
  Future<CorrectionResult> _correctWithServer(String input) async {
    try {
      final response = await http
          .post(
            Uri.parse(_serverUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'text': input}),
          )
          .timeout(const Duration(seconds: 15));
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      if (response.statusCode == 200 && data['ok'] == true) {
        return CorrectionResult.success((data['text'] ?? input).toString().trim());
      }
      return CorrectionResult.fail((data['error'] ?? '교정 실패').toString());
    } catch (e) {
      return const CorrectionResult.fail('네트워크 오류로 교정하지 못했습니다.');
    }
  }

  /// 사용자 본인 키로 OpenAI 직접 호출.
  Future<CorrectionResult> _correctWithOpenAI(String input, String key) async {
    try {
      final response = await http
          .post(
            Uri.parse(_openaiUrl),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $key',
            },
            body: jsonEncode({
              'model': 'gpt-4o-mini',
              'messages': [
                {'role': 'system', 'content': _systemPrompt},
                {'role': 'user', 'content': input},
              ],
              'temperature': 0.2,
            }),
          )
          .timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        final out = data['choices'][0]['message']['content'].toString().trim();
        return CorrectionResult.success(out);
      } else if (response.statusCode == 401) {
        return const CorrectionResult.fail('API 키가 올바르지 않습니다.');
      } else {
        return CorrectionResult.fail('교정 실패 (${response.statusCode})');
      }
    } catch (e) {
      return const CorrectionResult.fail('네트워크 오류로 교정하지 못했습니다.');
    }
  }
}
