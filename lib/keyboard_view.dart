import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'korean_composer.dart';
import 'ai_service.dart';

const _channel = MethodChannel('com.example.keyboard12345/ime');

// ── 키캡 입체감 ────────────────────────────────────────────────────────────────

/// 눌리지 않은 키가 배경에서 떠 있는 높이(dp). 이 값만큼 아래에 "옆면"이 그려지고,
/// 키를 누르면 그 두께가 0으로 줄면서 실제로 눌려 들어가는 느낌을 낸다.
const double _kKeyDepth = 4.0;

/// 같은 키 바운스 판정 간격(ms). 디지타이저 중복 보고는 보통 35ms 이내,
/// 사람이 의도한 같은 키 연타는 80ms 이상이라 그 사이값을 쓴다.
const int _kKeyBounceMs = 40;
const double _kKeyRadius = 10.0;

/// [c]의 명도를 [amount]만큼 올리거나(양수) 내린다(음수).
Color _shade(Color c, double amount) {
  final hsl = HSLColor.fromColor(c);
  return hsl.withLightness((hsl.lightness + amount).clamp(0.0, 1.0)).toColor();
}

/// 키 옆면(두께) 색. 밝은 키는 절대량으로, 어두운 키는 비율로 어둡게 해야
/// 라이트/다크 테마 양쪽에서 검게 뭉개지지 않고 두께가 보인다.
Color _edgeColor(Color face) {
  final hsl = HSLColor.fromColor(face);
  final l = hsl.lightness > 0.35 ? hsl.lightness - 0.15 : hsl.lightness * 0.5;
  return hsl.withLightness(l.clamp(0.0, 1.0)).toColor();
}

/// 키캡 장식. [t]는 눌림 정도(0=떠 있음, 1=완전히 눌림).
BoxDecoration _keyCapDecoration(Color face, double t) {
  final sunk = _kKeyDepth * t; // 키가 가라앉은 거리
  final edge = _kKeyDepth - sunk; // 남아 있는 옆면 두께
  return BoxDecoration(
    // 위가 밝고 아래가 어두운 미세한 그라데이션 → 볼록한 키캡
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [_shade(face, 0.04), face, _shade(face, -0.03)],
      stops: const [0.0, 0.55, 1.0],
    ),
    borderRadius: BorderRadius.circular(_kKeyRadius),
    boxShadow: [
      // 옆면: blur 0 → 같은 모양이 아래로 밀려 그려지며 두께가 된다
      if (edge > 0.05)
        BoxShadow(
          color: _edgeColor(face),
          offset: Offset(0, edge),
          blurRadius: 0,
        ),
      // 바닥 그림자
      BoxShadow(
        color: Color.fromRGBO(0, 0, 0, 0.22 * (1 - t) + 0.06),
        offset: Offset(0, edge + 1.5),
        blurRadius: 4,
        spreadRadius: -0.5,
      ),
    ],
  );
}

// ── Theme ──────────────────────────────────────────────────────────────────────

class KeyboardTheme {
  final String name;
  final Color swatch;
  final Color background;
  final Color charKey;
  final Color charKeyPressed;
  final Color actionKey;
  final Color actionKeyPressed;
  final Color activeKey;
  final Color activePressedKey;
  final Color charKeyText;
  final Color actionKeyText;

  const KeyboardTheme({
    required this.name,
    required this.swatch,
    required this.background,
    required this.charKey,
    required this.charKeyPressed,
    required this.actionKey,
    required this.actionKeyPressed,
    required this.activeKey,
    required this.activePressedKey,
    required this.charKeyText,
    required this.actionKeyText,
  });

  static const List<KeyboardTheme> presets = [
    KeyboardTheme(
      name: '라이트',
      swatch: Color(0xFFD1D5DB),
      background: Color(0xFFD1D5DB),
      charKey: Color(0xFFFFFFFF),
      charKeyPressed: Color(0xFFCCCCCC),
      actionKey: Color(0xFFADB5BD),
      actionKeyPressed: Color(0xFF9AA3AB),
      activeKey: Color(0xFF6B7280),
      activePressedKey: Color(0xFF505860),
      charKeyText: Color(0xDD000000),
      actionKeyText: Color(0xDD000000),
    ),
    KeyboardTheme(
      name: '다크',
      swatch: Color(0xFF1F2937),
      background: Color(0xFF111827),
      charKey: Color(0xFF374151),
      charKeyPressed: Color(0xFF4B5563),
      actionKey: Color(0xFF1F2937),
      actionKeyPressed: Color(0xFF374151),
      activeKey: Color(0xFF6B7280),
      activePressedKey: Color(0xFF9CA3AF),
      charKeyText: Color(0xFFFFFFFF),
      actionKeyText: Color(0xB3FFFFFF),
    ),
    KeyboardTheme(
      name: '블루',
      swatch: Color(0xFF3B82F6),
      background: Color(0xFFBFDBFE),
      charKey: Color(0xFFEFF6FF),
      charKeyPressed: Color(0xFFBFDBFE),
      actionKey: Color(0xFF3B82F6),
      actionKeyPressed: Color(0xFF2563EB),
      activeKey: Color(0xFF1D4ED8),
      activePressedKey: Color(0xFF1E40AF),
      charKeyText: Color(0xDD000000),
      actionKeyText: Color(0xFFFFFFFF),
    ),
    KeyboardTheme(
      name: '핑크',
      swatch: Color(0xFFEC4899),
      background: Color(0xFFFBCFE8),
      charKey: Color(0xFFFFF0F7),
      charKeyPressed: Color(0xFFFBCFE8),
      actionKey: Color(0xFFEC4899),
      actionKeyPressed: Color(0xFFDB2777),
      activeKey: Color(0xFFBE185D),
      activePressedKey: Color(0xFF9D174D),
      charKeyText: Color(0xDD000000),
      actionKeyText: Color(0xFFFFFFFF),
    ),
    KeyboardTheme(
      name: '민트',
      swatch: Color(0xFF10B981),
      background: Color(0xFFA7F3D0),
      charKey: Color(0xFFECFDF5),
      charKeyPressed: Color(0xFFA7F3D0),
      actionKey: Color(0xFF10B981),
      actionKeyPressed: Color(0xFF059669),
      activeKey: Color(0xFF047857),
      activePressedKey: Color(0xFF065F46),
      charKeyText: Color(0xDD000000),
      actionKeyText: Color(0xFFFFFFFF),
    ),
    KeyboardTheme(
      name: '퍼플',
      swatch: Color(0xFF8B5CF6),
      background: Color(0xFFDDD6FE),
      charKey: Color(0xFFF5F3FF),
      charKeyPressed: Color(0xFFDDD6FE),
      actionKey: Color(0xFF8B5CF6),
      actionKeyPressed: Color(0xFF7C3AED),
      activeKey: Color(0xFF6D28D9),
      activePressedKey: Color(0xFF5B21B6),
      charKeyText: Color(0xDD000000),
      actionKeyText: Color(0xFFFFFFFF),
    ),
  ];
}

// ── Emoji data ────────────────────────────────────────────────────────────────

const _emojiTabIcons = ['😊', '👋', '❤️', '🐾', '🍔'];
const _emojiData = [
  // Smileys
  [
    '😀',
    '😃',
    '😄',
    '😁',
    '😆',
    '😅',
    '😂',
    '🤣',
    '🥲',
    '🥹',
    '😊',
    '😇',
    '🙂',
    '🙃',
    '😉',
    '😌',
    '😍',
    '🥰',
    '😘',
    '😗',
    '😙',
    '😚',
    '😋',
    '😛',
    '😝',
    '😜',
    '🤪',
    '🤨',
    '🧐',
    '🤓',
    '😎',
    '🥸',
    '🤩',
    '🥳',
    '😏',
    '😒',
    '😞',
    '😔',
    '😟',
    '😕',
    '🫤',
    '😣',
    '😖',
    '😫',
    '😩',
    '🥺',
    '😢',
    '😭',
    '😤',
    '😠',
    '😡',
    '🤬',
    '🤯',
    '😳',
    '🥵',
    '🥶',
    '😱',
    '😨',
    '😰',
    '😥',
    '😓',
    '🤔',
    '🤭',
    '😶',
    '😐',
    '😑',
    '😬',
    '🙄',
    '😯',
    '😦',
    '😧',
    '😮',
    '😲',
    '🥱',
    '😴',
    '🤤',
    '😷',
    '🤒',
    '🤕',
    '🤢',
    '🤮',
    '🤧',
  ],
  // Hands & people
  [
    '👋',
    '🤚',
    '🖐',
    '✋',
    '🖖',
    '👌',
    '🤌',
    '🤏',
    '✌️',
    '🤞',
    '🤟',
    '🤘',
    '🤙',
    '👈',
    '👉',
    '👆',
    '👇',
    '☝️',
    '👍',
    '👎',
    '✊',
    '👊',
    '🤛',
    '🤜',
    '👏',
    '🙌',
    '🫶',
    '👐',
    '🤲',
    '🤝',
    '🙏',
    '💪',
    '🦾',
    '👀',
    '👅',
    '👄',
    '💋',
    '🧑',
    '👦',
    '👧',
    '👨',
    '👩',
    '🧓',
    '👴',
    '👵',
    '👶',
    '🧒',
    '🧑‍💻',
    '🧑‍🎤',
    '🧑‍🍳',
    '🧑‍🎨',
    '🧑‍🚀',
  ],
  // Hearts & symbols
  [
    '❤️',
    '🧡',
    '💛',
    '💚',
    '💙',
    '💜',
    '🖤',
    '🤍',
    '🤎',
    '💔',
    '❤️‍🔥',
    '💕',
    '💞',
    '💓',
    '💗',
    '💖',
    '💘',
    '💝',
    '💟',
    '🔥',
    '⭐',
    '🌟',
    '💫',
    '✨',
    '🎉',
    '🎊',
    '🎈',
    '🎁',
    '🎀',
    '🏆',
    '🥇',
    '💯',
    '💢',
    '💥',
    '💦',
    '💨',
    '💬',
    '💭',
    '💤',
    '🔔',
    '🎵',
    '🎶',
    '🎤',
    '📱',
    '💻',
    '⌚',
    '📷',
    '🎮',
    '🎲',
    '🎯',
    '👾',
    '🕹️',
    '🎧',
    '📣',
    '🔑',
  ],
  // Nature & animals
  [
    '🐶',
    '🐱',
    '🐭',
    '🐹',
    '🐰',
    '🦊',
    '🐻',
    '🐼',
    '🐨',
    '🐯',
    '🦁',
    '🐮',
    '🐷',
    '🐸',
    '🐵',
    '🙈',
    '🙉',
    '🙊',
    '🐔',
    '🐧',
    '🐦',
    '🦆',
    '🦅',
    '🦉',
    '🦇',
    '🐺',
    '🐗',
    '🐴',
    '🦄',
    '🐝',
    '🦋',
    '🐌',
    '🐞',
    '🦗',
    '🌸',
    '🌹',
    '🌺',
    '🌻',
    '🌼',
    '🌷',
    '🍀',
    '🌿',
    '🍃',
    '🌱',
    '🌲',
    '🌳',
    '🌴',
    '🍄',
    '🌊',
    '🌈',
    '🌙',
    '☀️',
    '⛅',
    '❄️',
    '🌧',
    '⛈',
  ],
  // Food & drink
  [
    '🍎',
    '🍐',
    '🍊',
    '🍋',
    '🍌',
    '🍉',
    '🍇',
    '🍓',
    '🫐',
    '🍒',
    '🍑',
    '🥝',
    '🍅',
    '🥑',
    '🍆',
    '🥦',
    '🥕',
    '🌽',
    '🍔',
    '🍟',
    '🍕',
    '🌭',
    '🌮',
    '🌯',
    '🥙',
    '🥚',
    '🍳',
    '🥞',
    '🧇',
    '🥓',
    '🍖',
    '🍗',
    '🧀',
    '🍱',
    '🍣',
    '🍜',
    '🍝',
    '🍛',
    '🍲',
    '🥗',
    '🍿',
    '🍦',
    '🍧',
    '🍨',
    '🍰',
    '🎂',
    '🍭',
    '🍬',
    '🍫',
    '🍩',
    '🍪',
    '☕',
    '🍵',
    '🧋',
    '🥤',
    '🍺',
    '🍻',
    '🥂',
    '🍷',
    '🧃',
    '🥛',
    '🍼',
  ],
];

// ── Keyboard ───────────────────────────────────────────────────────────────────

enum KeyboardMode { english, korean, number, emoji, symbol }

class KeyboardView extends StatefulWidget {
  /// 제공하면 MethodChannel 대신 이 컨트롤러에 직접 텍스트를 기록합니다 (프리뷰 모드).
  final TextEditingController? previewController;

  /// 탭 간격 판정용 시계 (ms). 테스트에서 가짜 시계를 주입할 때만 사용.
  final int Function()? nowMs;

  const KeyboardView({super.key, this.previewController, this.nowMs});

  @override
  State<KeyboardView> createState() => _KeyboardViewState();
}

class _KeyboardViewState extends State<KeyboardView> {
  KeyboardMode _mode = KeyboardMode.korean;
  KeyboardMode _modeBeforeEmoji = KeyboardMode.korean;
  bool _capsLock = false;
  final KoreanComposer _composer = KoreanComposer();

  // ── AI 맞춤법 교정 ──────────────────────────────────────────────────────
  final AiService _ai = AiService();
  String _openaiKey = ''; // 설정에서 저장한 OpenAI API 키
  bool _correcting = false; // 교정 요청 진행 중 (버튼 스피너)
  // 기기 내 교정(Gemini Nano) 상태: unknown|available|downloadable|downloading|unavailable|error:…
  String _onDeviceStatus = 'unknown';
  DateTime? _onDeviceProbedAt;
  bool _onDeviceDownloadAsked = false;
  String? _correctionMsg; // 토스트성 안내 메시지 (null이면 숨김)
  Timer? _correctionMsgTimer;
  final TextEditingController _keyCtrl = TextEditingController();
  bool _keyVisible = false; // 설정에서 API 키 평문 보기 토글

  // ── IME Action (앱이 요청하는 엔터키 동작) ─────────────────────────────
  // 0=NONE(줄바꿈), 1=NONE, 2=GO, 3=SEARCH, 4=SEND, 5=NEXT, 6=DONE
  int _imeAction = 0;

  // ── Settings ──────────────────────────────────────────────────────────────
  bool _showingSettings = false;
  bool _hapticEnabled = false;
  bool _soundEnabled = false;
  int _themeIndex = 0;

  // 키보드 높이 (280~440dp)
  int _keyboardHeight = 430;
  // 숫자행 항상 표시
  bool _showNumberRow = false;
  // 한영 전환 방식: 0=탭, 1=길게누름
  int _langToggleMode = 0;
  // 진동 강도: 0=약, 1=중, 2=강
  int _hapticLevel = 1;
  // 소리 볼륨 (0.0~1.0)
  double _soundVolume = 0.5;
  // 소리 테마: 0=기본, 1=타자기, 2=부드러움
  int _soundTheme = 0;

  // 키보드 레이아웃: 'standard' (천지인/단모음 혼합 느낌의 기존 레이아웃), 'full' (두벌식 풀 키보드)
  String _layoutType = 'standard';
  // 일반 레이아웃 연타 업그레이드(2/3탭 획/된소리)
  bool _multiTapUpgradeEnabled = true;

  // ── Clipboard ─────────────────────────────────────────────────────────────
  List<String> _clipboardHistory = [];
  bool _showingClipboard = false;

  // ── Emoji ─────────────────────────────────────────────────────────────────
  int _emojiCategoryIndex = 0;

  // ── 쌍자음 ────────────────────────────────────────────────────────────────
  bool _ssangMode = false;
  static const Map<String, String> _ssangMap = {
    'ㄱ': 'ㄲ',
    'ㄷ': 'ㄸ',
    'ㅂ': 'ㅃ',
    'ㅅ': 'ㅆ',
    'ㅈ': 'ㅉ',
  };

  // ── Nav bar height (from native Android, since viewPadding.bottom = 0 in IME) ──
  double _nativeNavBarHeight = 0;

  // ── Preview mode ──────────────────────────────────────────────────────────
  bool get _isPreview => widget.previewController != null;
  String _previewComposing = '';

  String get _previewBase {
    final ctrl = widget.previewController!;
    if (_previewComposing.isNotEmpty && ctrl.text.endsWith(_previewComposing)) {
      return ctrl.text.substring(
        0,
        ctrl.text.length - _previewComposing.length,
      );
    }
    return ctrl.text;
  }

  void _previewUpdate(String base, String composing) {
    _previewComposing = composing;
    final ctrl = widget.previewController!;
    ctrl.text = base + composing;
    ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
  }

  KeyboardTheme get _theme => KeyboardTheme.presets[_themeIndex];

  // ── Init ──────────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _loadSettings();
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  /// 키보드가 올라올 때마다: 기기 내 교정 가능 여부를 확인하고(1분에 한 번),
  /// 기기 내 교정이 안 되는 기기면 서버 함수를 미리 깨워 둔다.
  Future<void> _prepareCorrection() async {
    if (_isPreview) return;
    final now = DateTime.now();
    if (_onDeviceProbedAt == null ||
        now.difference(_onDeviceProbedAt!) > const Duration(minutes: 1)) {
      _onDeviceProbedAt = now;
      try {
        final st =
            await _channel.invokeMethod<String>('onDeviceProofreadStatus') ??
            'unavailable';
        if (mounted) setState(() => _onDeviceStatus = st);
        if (st == 'downloadable' && !_onDeviceDownloadAsked) {
          // AICore 가 모델을 관리한다(보통 Wi-Fi 에서만 받음). 한 번만 요청해 두고 결과는 다음 확인 때 반영.
          _onDeviceDownloadAsked = true;
          _channel
              .invokeMethod('onDeviceProofreadDownload')
              .then((r) {
                final m = (r as Map?) ?? {};
                if (mounted && m['ok'] == true)
                  setState(() => _onDeviceStatus = 'available');
              })
              .catchError((_) {});
        }
      } catch (_) {
        if (mounted) setState(() => _onDeviceStatus = 'unavailable');
      }
    }
    if (_onDeviceStatus != 'available') _ai.warmUp();
  }

  /// 기기 내 교정 시도. 못 하면 null 을 돌려주고 호출부가 클라우드로 넘어간다.
  Future<String?> _correctOnDevice(String text) async {
    if (_onDeviceStatus != 'available') return null;
    try {
      final r = await _channel
          .invokeMethod('onDeviceProofread', {'text': text})
          .timeout(const Duration(seconds: 12));
      final m = (r as Map?) ?? {};
      if (m['ok'] == true) return (m['text'] ?? '').toString().trim();
    } catch (_) {}
    return null;
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'reset') {
      _prepareCorrection();
      _composer.reset();
      if (_mode == KeyboardMode.emoji) {
        _mode = _modeBeforeEmoji;
      }
      _lastKey = null;
      _tapCount = 0;
      _ssangMode = false;
      final args = call.arguments as Map?;
      _imeAction = (args?['imeAction'] as int?) ?? 0;
      // 마지막 사용 모드 복원 (숫자/영문/한글)
      // iOS 키보드 익스텐션은 shared_preferences 미등록 환경일 수 있으므로 try-catch 처리
      try {
        final prefs = await SharedPreferences.getInstance();
        final savedMode = prefs.getInt('lastKeyboardMode');
        if (savedMode != null &&
            savedMode >= 0 &&
            savedMode < KeyboardMode.values.length) {
          final m = KeyboardMode.values[savedMode];
          if (m != KeyboardMode.emoji) {
            _mode = m;
            _modeBeforeEmoji = m;
          }
        }
      } catch (_) {
        // 플러그인 미등록 환경(iOS 익스텐션 등)에서는 기본 모드 유지
      }
      setState(() {});
    } else if (call.method == 'cursorMoved') {
      // 사용자가 커서를 composing 영역 밖으로 이동 → composer만 초기화 (모드 유지)
      // 확정 대기 중(pending) 음절이 있으면 버리지 말고 먼저 커밋한다 —
      // 리셋이 pending을 지우면 방금 완성된 글자가 통째로 증발한다.
      final orphan = _composer.pending;
      if (orphan.isNotEmpty) _commitText(orphan);
      _composer.reset();
      _lastKey = null;
      _tapCount = 0;
      _splitUndo = null;
      _ssangMode = false;
    } else if (call.method == 'setNavBarHeight') {
      final h = (call.arguments as Map)['height'] as int? ?? 0;
      setState(() => _nativeNavBarHeight = h.toDouble());
    }
  }

  Future<void> _loadSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final height = prefs.getInt('keyboardHeight') ?? 430;
      final savedMode = prefs.getInt('lastKeyboardMode');
      setState(() {
        if (savedMode != null &&
            savedMode >= 0 &&
            savedMode < KeyboardMode.values.length) {
          _mode = KeyboardMode.values[savedMode];
          if (_mode == KeyboardMode.emoji) _mode = KeyboardMode.korean;
          _modeBeforeEmoji = _mode;
        }
        _hapticEnabled = prefs.getBool('haptic') ?? false;
        _soundEnabled = prefs.getBool('sound') ?? false;
        // 구버전/다른 빌드가 저장한 인덱스가 현재 프리셋 범위를 벗어나도
        // RangeError로 키보드가 죽지 않게 clamp (마이그레이션 크래시 방지)
        _themeIndex = (prefs.getInt('theme') ?? 0)
            .clamp(0, KeyboardTheme.presets.length - 1);
        _keyboardHeight = height;
        _showNumberRow = prefs.getBool('showNumberRow') ?? false;
        _langToggleMode = prefs.getInt('langToggleMode') ?? 0;
        _hapticLevel = prefs.getInt('hapticLevel') ?? 1;
        _soundVolume = prefs.getDouble('soundVolume') ?? 0.5;
        _soundTheme = prefs.getInt('soundTheme') ?? 0;
        _layoutType = prefs.getString('layoutType') ?? 'standard';
        _multiTapUpgradeEnabled =
            prefs.getBool('multiTapUpgradeEnabled') ?? true;
        _clipboardHistory = prefs.getStringList('clipboardHistory') ?? [];
        _openaiKey = prefs.getString('openaiApiKey') ?? '';
      });
      _keyCtrl.text = _openaiKey;
      // 네이티브 뷰 높이 동기화 (키보드가 앱 화면 가리는 문제 방지)
      if (!_isPreview) {
        _channel.invokeMethod('updateKeyboardHeight', {'height': height});
      }
    } catch (_) {
      // 프리뷰 모드 등 플러그인 미등록 환경에서는 기본값 사용
    }
  }

  Future<void> _saveBool(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  Future<void> _saveInt(String key, int value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(key, value);
  }

  Future<void> _saveDouble(String key, double value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(key, value);
  }

  Future<void> _saveString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  void _triggerFeedback() {
    if (_isPreview) return;
    if (_hapticEnabled)
      _channel.invokeMethod('vibrate', {'level': _hapticLevel});
    if (_soundEnabled)
      _channel.invokeMethod('playKeySound', {
        'volume': _soundVolume,
        'theme': _soundTheme,
      });
  }

  // ── Clipboard ─────────────────────────────────────────────────────────────

  Future<void> _openClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (data?.text != null && data!.text!.isNotEmpty) {
        _addToClipboardHistory(data.text!);
      }
    } catch (_) {}
    setState(() {
      _showingClipboard = true;
      _showingSettings = false;
    });
  }

  void _addToClipboardHistory(String text) {
    if (text.length > 300) return; // 너무 긴 텍스트 제외
    _clipboardHistory.remove(text); // 중복 제거 후 최신으로 추가
    _clipboardHistory.add(text);
    if (_clipboardHistory.length > 20) _clipboardHistory.removeAt(0);
    _saveClipboardHistory();
  }

  Future<void> _saveClipboardHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('clipboardHistory', _clipboardHistory);
    } catch (_) {}
  }

  Future<void> _clearClipboardHistory() async {
    setState(() => _clipboardHistory.clear());
    await _saveClipboardHistory();
  }

  // ── Tap detection ─────────────────────────────────────────────────────────
  String? _lastKey;
  int _lastKeyMs = 0;
  int _tapCount = 0;

  int _nowMs() => widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;

  // 터치 패널 바운스(한 번 눌렀는데 down-up-down으로 중복 보고) 필터.
  // 같은 키의 재입력이 사람의 최속 연타(약 80ms)보다 훨씬 짧은 간격으로
  // 들어오면 기기 오작동으로 보고 버린다. 서로 다른 키는 간격과 무관하게
  // 모두 통과시켜 두 손가락 빠른 입력을 막지 않는다.
  String? _lastDownKey;
  int _lastDownMs = 0;

  bool _isGhostRepeat(String key) {
    final now = _nowMs();
    if (key == _lastDownKey && (now - _lastDownMs) < _kKeyBounceMs) {
      return true; // 타임스탬프는 갱신하지 않는다 (마지막 '정상' 입력 기준 유지)
    }
    _lastDownKey = key;
    _lastDownMs = now;
    return false;
  }

  // 연타 판정창. 일반 자리는 250ms. 받침 자리의 ㄱㄱ은 "피코(승격)"와
  // "먹고(받침+새 초성)"가 겹치는데, 고정 시간으론 못 가른다(보통 더블탭이
  // 150ms보다 느려서 피코트가 픽ㄱ…로 깨졌다). 대신 타이핑 리듬을 본다:
  // 의도적 더블탭은 직전 키 간격보다 뚜렷이 빠르고(<70%), 먹고처럼 흐르는
  // 입력은 일정한 리듬이라 비슷하다.
  static const _doubleTapMs = 250;
  static const _jongUpgradeMs = 150;      // 이 이하는 리듬과 무관하게 승격
  static const _rhythmRatio = 0.7;        // 직전 간격 대비 이 비율보다 빠르면 승격
  int _prevKeyGapMs = 0;                  // 직전 키 간격 (리듬 기준)
  // 받침 분리 판정 직후, 다음 키로 소급 교정할 때 쓸 정보 (분리키, 승격자)
  (String, String)? _splitUndo;

  /// 숫자 모드 더블탭 업그레이드
  static const Map<String, String> _numberDoubleMap = {
    '-': '_',
    '+': '=',
    '!': '%',
    '?': '&',
  };

  /// 2번 탭 → 획 추가 (ㄱ→ㅋ, ㅈ→ㅊ). 모음은 쌍모음(ㅏ→ㅑ).
  /// 쌍자음은 '쌍' 버튼이 기본이고, 연타로는 3번 탭에서 나온다.
  static const Map<String, String> _keyUpgrade = {
    'ㅏ': 'ㅑ',
    'ㅓ': 'ㅕ',
    'ㅗ': 'ㅛ',
    'ㅜ': 'ㅠ',
    'ㅐ': 'ㅒ',
    'ㅔ': 'ㅖ',
    'ㄱ': 'ㅋ',
    'ㄷ': 'ㅌ',
    'ㅂ': 'ㅍ',
    'ㅅ': 'ㅆ',
    'ㅇ': 'ㅎ',
    'ㅈ': 'ㅊ',
  };

  /// 3번 탭 → 쌍자음 (획 다음 쌍).
  static const Map<String, String> _keyUpgrade3 = {
    'ㄱ': 'ㄲ',
    'ㄷ': 'ㄸ',
    'ㅂ': 'ㅃ',
    'ㅈ': 'ㅉ',
  };

  // ── Layout definitions ────────────────────────────────────────────────────

  static const _numberRow = ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0'];

  static const _numberRows = [
    ['1', '2', '3', '!', '?', '/', '('],
    ['4', '5', '6', '#', '-', '+', ')'],
    ['7', '8', '9', '0', '@', '.', '*'],
  ];

  static const _koreanRows = [
    ['ㄱ', 'ㄴ', 'ㄷ', 'ㅏ', 'ㅓ'],
    ['ㄹ', 'ㅁ', 'ㅂ', 'ㅡ', 'ㅣ'],
    ['ㅅ', 'ㅇ', 'ㅈ', 'ㅗ', 'ㅜ'],
  ];

  static const _koreanFullRows = [
    ['ㅂ', 'ㅈ', 'ㄷ', 'ㄱ', 'ㅅ', 'ㅛ', 'ㅕ', 'ㅑ', 'ㅐ', 'ㅔ'],
    ['ㅁ', 'ㄴ', 'ㅇ', 'ㄹ', 'ㅎ', 'ㅗ', 'ㅓ', 'ㅏ', 'ㅣ'],
    ['ㅋ', 'ㅌ', 'ㅊ', 'ㅍ', 'ㅠ', 'ㅜ', 'ㅡ'],
  ];

  static const _englishRows = [
    ['q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p'],
    ['a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', "'"],
    ['-', 'z', 'x', 'c', 'v', 'b', 'n', 'm', '.,', '?'],
  ];

  static const _symbolRows = [
    ['!', '@', '#', '\$', '%', '^', '&', '*', '(', ')'],
    ['-', '_', '=', '+', '[', ']', '{', '}', '\\', '|'],
    ['`', '~', ';', ':', '"', "'", '<', '>', ',', '.'],
  ];

  // ── IME communication ─────────────────────────────────────────────────────

  void _commitText(String text) {
    if (text.isEmpty) return;
    if (_isPreview) {
      setState(() => _previewUpdate(_previewBase + text, ''));
    } else {
      _channel.invokeMethod('commitText', {'text': text});
    }
  }

  /// 확정된 음절 커밋 + 조합 중 음절 갱신을 한 번에 처리한다.
  /// 두 번의 개별 IME 호출로 나누면 그 사이에 앱이 중간 상태를 보고
  /// selection 콜백을 되쏘아 조합이 끊기는 경우가 있다.
  void _flushComposer() {
    final pending = _composer.pending;
    final composing = _composer.composing;
    if (pending.isNotEmpty) _composer.clearPending();

    if (_isPreview) {
      setState(() {
        if (pending.isNotEmpty) _previewUpdate(_previewBase + pending, '');
        _previewUpdate(_previewBase, composing);
      });
      return;
    }
    if (pending.isEmpty) {
      _channel.invokeMethod('setComposingText', {'text': composing});
    } else {
      _channel.invokeMethod('commitAndCompose', {
        'commit': pending,
        'composing': composing,
      });
    }
  }

  void _replaceComposing(String text) {
    if (_isPreview) {
      setState(() => _previewUpdate(_previewBase, text));
    } else {
      _channel.invokeMethod('replaceComposing', {'text': text});
    }
  }

  void _deleteBack() {
    if (_isPreview) {
      setState(() {
        if (_previewComposing.isNotEmpty) {
          _previewUpdate(_previewBase, '');
        } else {
          final t = widget.previewController!.text;
          if (t.isNotEmpty) _previewUpdate(t.substring(0, t.length - 1), '');
        }
      });
    } else {
      _channel.invokeMethod('deleteSurroundingText');
    }
  }

  void _sendAction() {
    // 조합 중인 한글 먼저 커밋
    String koreanText = '';
    if (_mode == KeyboardMode.korean) {
      koreanText = _composer.commitAll();
      if (koreanText.isNotEmpty && !_isPreview) {
        _channel.invokeMethod('switchModeCommit', {'text': koreanText});
      }
    }
    _lastKey = null;
    _tapCount = 0;
    if (_isPreview) {
      setState(() => _previewUpdate('$_previewBase$koreanText\n', ''));
    } else if (_imeAction == 0 || _imeAction == 1) {
      // IME_ACTION_UNSPECIFIED(0) / IME_ACTION_NONE(1): 줄바꿈
      _channel.invokeMethod('commitText', {'text': '\n'});
    } else {
      // GO(2), SEARCH(3), SEND(4), NEXT(5), DONE(6): 앱 요청 액션 수행
      _channel.invokeMethod('performEditorAction');
    }
  }

  // ── AI 맞춤법 교정 ──────────────────────────────────────────────────────

  String _onDeviceStatusLabel() {
    switch (_onDeviceStatus) {
      case 'available':
        return '기기 내 교정(Gemini Nano): 사용 중 — 인터넷 없이 바로 교정';
      case 'downloadable':
      case 'downloading':
        return '기기 내 교정(Gemini Nano): 모델 내려받는 중 — 끝나면 자동 전환 (그동안 클라우드 교정)';
      case 'unknown':
        return '기기 내 교정: 확인 중';
      default:
        return '기기 내 교정: 이 기기는 미지원 — 클라우드 교정 사용';
    }
  }

  void _showCorrectionMsg(String msg) {
    _correctionMsgTimer?.cancel();
    setState(() => _correctionMsg = msg);
    _correctionMsgTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _correctionMsg = null);
    });
  }

  /// 커서 앞 문장을 읽어 AI로 교정하고, 원문을 교정문으로 교체한다.
  Future<void> _runCorrection() async {
    if (_correcting || _isPreview) return;
    _triggerFeedback();

    // 1) 진행 중인 한글 조합을 먼저 확정해 문장에 포함시킨다.
    if (_mode == KeyboardMode.korean) {
      final tail = _composer.commitAll();
      if (tail.isNotEmpty) {
        _channel.invokeMethod('switchModeCommit', {'text': tail});
      }
    }
    _composer.reset();
    _lastKey = null;
    _tapCount = 0;
    _ssangMode = false;

    setState(() => _correcting = true);
    try {
      // 2) 커서 앞 문장을 읽어온다 (최대 500자).
      final before =
          await _channel.invokeMethod<String>('getTextBeforeCursor', {
            'length': 500,
          }) ??
          '';
      if (before.trim().isEmpty) {
        _showCorrectionMsg('교정할 글자가 없어요');
        return;
      }
      // 3) 기기 내 교정(Gemini Nano) 먼저, 안 되면 클라우드.
      var corrected = await _correctOnDevice(before);
      var viaDevice = corrected != null;
      if (corrected == null) {
        final res = await _ai.correctTypo(before, apiKey: _openaiKey);
        if (!res.ok) {
          _showCorrectionMsg(res.error ?? '교정 실패');
          return;
        }
        corrected = res.text;
      }
      if (corrected == before) {
        _showCorrectionMsg('고칠 곳이 없어요 ✓');
        return;
      }
      // 4) 읽은 만큼 지우고 교정문으로 교체.
      _channel.invokeMethod('replaceTextBeforeCursor', {
        'oldLen': before.length,
        'newText': corrected,
      });
      _showCorrectionMsg(viaDevice ? '교정했어요 ✨ (기기 내)' : '교정했어요 ✨');
    } finally {
      if (mounted) setState(() => _correcting = false);
    }
  }

  // ── Key handlers ──────────────────────────────────────────────────────────

  void _onKey(String key) {
    if (_isGhostRepeat(key)) return;
    if (_mode == KeyboardMode.korean) {
      String actualKey = key;
      if (_ssangMode && _ssangMap.containsKey(key)) {
        actualKey = _ssangMap[key]!;
        _ssangMode = false; // 한 글자 입력 후 자동 해제 → 쌍 버튼 UI 갱신
        setState(() {}); // 쌍 버튼 색상 변경만을 위한 rebuild
      }
      _handleKorean(actualKey);
    } else if (key == '.,') {
      _handleDotComma();
    } else if (_mode == KeyboardMode.number &&
        _numberDoubleMap.containsKey(key)) {
      _handleNumberDouble(key);
    } else {
      _lastKey = null;
      final toSend = (_mode == KeyboardMode.english && _capsLock)
          ? key.toUpperCase()
          : key;
      _commitText(toSend);
    }
  }

  void _handleNumberDouble(String key) {
    final nowMs = _nowMs();
    final isDouble = _lastKey == key && (nowMs - _lastKeyMs) < _doubleTapMs;
    _lastKey = key;
    _lastKeyMs = nowMs;

    if (isDouble) {
      // 두 번째 탭: 앞 문자 지우고 업그레이드 문자 입력
      _deleteBack();
      _commitText(_numberDoubleMap[key]!);
    } else {
      _commitText(key);
    }
  }

  void _handleDotComma() {
    final nowMs = _nowMs();
    final isDouble = _lastKey == '.,' && (nowMs - _lastKeyMs) < _doubleTapMs;
    _lastKey = '.,';
    _lastKeyMs = nowMs;

    if (isDouble) {
      // 두 번째 탭: 앞의 '.'를 지우고 ','로 교체
      _deleteBack();
      _commitText(',');
    } else {
      _commitText('.');
    }
  }

  void _handleKorean(String key) {
    if (_layoutType == 'full' || !_multiTapUpgradeEnabled) {
      // 풀키보드이거나 연타 업그레이드 옵션이 꺼진 경우: 일반 두벌식 입력만 처리
      // 이전 레이아웃에서 남은 연타 상태가 다시 사용되지 않도록 함께 끊는다.
      _lastKey = null;
      _tapCount = 0;
      _composer.input(key);
      _flushComposer();
      return;
    }
    // 직전 키에서 받침 분리로 초성이 홀로 남은 상태라면, 이번 키로 판정을
    // 확정한다: 모음이면 분리가 맞고(먹고), 자음/공백이면 홀로 남는 자음은
    // 있을 수 없으므로 받침 승격(싶다)으로 소급 교정한다.
    final splitUndo = _splitUndo;
    _splitUndo = null;
    if (splitUndo != null && !KoreanComposer.isVowel(key)) {
      if (_composer.undoJongSplit(splitUndo.$1, splitUndo.$2)) {
        // 직전 확정 글자(예: 십)만 제거 → 조합이 '싶'으로 복원됨
        if (_isPreview) {
          // 프리뷰의 _deleteBack은 조합 글자를 지우므로, 확정부 마지막
          // 글자만 직접 걷어낸다 (조합 중인 홀로 선 초성은 유지).
          final base = _previewBase;
          if (base.isNotEmpty) {
            setState(() => _previewUpdate(
                base.substring(0, base.length - 1), _previewComposing));
          }
        } else {
          _deleteBack();
        }
      }
    }

    final nowMs = _nowMs();
    final gapMs = nowMs - _lastKeyMs;
    final prevGapMs = _prevKeyGapMs;
    final isRepeat = key == _lastKey && gapMs < _doubleTapMs;

    if (isRepeat) {
      _tapCount++;
    } else {
      _tapCount = 1;
    }
    _lastKey = key;
    _lastKeyMs = nowMs;
    _prevKeyGapMs = gapMs;

    // 받침 자리의 연타는 "피코(ㄱㄱ→ㅋ 승격)"일 수도, "먹고(받침ㄱ+초성ㄱ)"일
    // 수도 있다. 승격으로 보는 경우: 아주 빠른 연타(<150ms)거나, 직전 키
    // 간격보다 뚜렷이 빠른 연타(리듬 끊김 = 의도적 더블탭). 먹고처럼 일정한
    // 리듬으로 흐르는 입력만 받침+새 초성으로 분리하고, 이번 탭을 새 음절의
    // 첫 탭으로 취급해 연타 카운트를 되돌린다.
    final deliberateDoubleTap = gapMs < _jongUpgradeMs ||
        (prevGapMs > 0 && gapMs < prevGapMs * _rhythmRatio);
    if (isRepeat && _tapCount == 2 && _composer.hasFinalConsonant &&
        !deliberateDoubleTap) {
      _tapCount = 1;
      _composer.input(key);
      _flushComposer();
      // 다음 키가 자음/공백이면 이 초성이 홀로 남는다 → 소급 교정 대비 기록
      final upgraded = _keyUpgrade[key];
      if (upgraded != null && _composer.currentConsonant == key) {
        _splitUndo = (key, upgraded);
      }
      return;
    }

    // ── 3번 탭: 쌍자음 (ㄱ×3→ㄲ 등) ──────────────────────────────────────
    if (_tapCount == 3 && _keyUpgrade3.containsKey(key)) {
      final upgraded3 = _keyUpgrade3[key]!;
      final replaced = _composer.replaceCurrentConsonant(upgraded3);
      if (replaced) {
        // 겹받침 분리(줁→준+ㅉ)로 확정 음절이 pending에 생길 수 있다.
        // 커밋 없이 조합만 교체하면 그 음절이 화면에서 사라지므로 flush로
        // 원자 처리한다 (commitText가 조합 영역을 교체 → 커밋+재조합 한 번에).
        _flushComposer();
        return;
      }
      // 현재 조합을 교체할 수 없으면 독립 자음으로 입력
      _composer.input(upgraded3);
      _flushComposer();
      return;
    }

    // ── 2번 탭: 획 추가 (ㄱ→ㅋ, ㅏ→ㅑ 등) ───────────────────────────────
    if (_tapCount == 2 && _keyUpgrade.containsKey(key)) {
      final upgraded = _keyUpgrade[key]!;
      bool replaced = false;
      if (KoreanComposer.isVowel(key)) {
        replaced = _composer.replaceCurrentVowel(upgraded);
      } else {
        replaced = _composer.replaceCurrentConsonant(upgraded);
      }
      if (replaced) {
        // 겹받침 병합 시도: "만" 확정 + "ㅎ" → "많" 으로 병합
        if (!KoreanComposer.isVowel(key) && _composer.tryMergeCompoundJong()) {
          // 직전 확정 글자 삭제 후 병합된 음절로 교체
          _deleteBack();
          _replaceComposing(_composer.composing);
        } else {
          // 겹받침 분리(줁→준+ㅊ)가 pending에 확정 음절을 만들 수 있으므로
          // 조합 교체가 아니라 flush로 커밋+재조합을 원자 처리한다.
          _flushComposer();
        }
        return;
      }
      _composer.input(upgraded);
      _flushComposer();
      return;
    }

    // ── 1번 탭 (또는 4번 이상): 일반 입력 ────────────────────────────────
    _composer.input(key);
    _flushComposer();
    // 키보드 UI 자체는 변하지 않으므로 setState 불필요
  }

  void _onDelete() {
    // 삭제 후 같은 키를 다시 누르면 연타 업그레이드로 오인해 엉뚱한 자모가
    // 들어가던 문제 → 삭제 시점에 연타 상태를 끊는다.
    _lastKey = null;
    _tapCount = 0;
    _splitUndo = null;
    if (_mode == KeyboardMode.korean) {
      final hadComposing = _composer.backspace();
      _flushComposer();
      if (!hadComposing) _deleteBack();
      // 삭제 시 키보드 UI 자체는 변하지 않으므로 setState 불필요
    } else {
      _deleteBack();
    }
  }

  void _commitKoreanAndSwitch(void Function() switchFn) {
    if (_mode == KeyboardMode.korean) {
      final text = _composer.commitAll();
      if (_isPreview) {
        setState(() => _previewUpdate(_previewBase + text, ''));
      } else {
        // 원자적으로 composing commit + 종료 (두 단계 비동기 타이밍 문제 방지)
        _channel.invokeMethod('switchModeCommit', {'text': text});
      }
    }
    _ssangMode = false;
    _lastKey = null; // 더블탭 상태 초기화 (모드 전환 후 오입력 방지)
    _tapCount = 0;
    _splitUndo = null;
    setState(switchFn);
    if (_mode != KeyboardMode.emoji) _saveInt('lastKeyboardMode', _mode.index);
  }

  void _onRotate() {
    _commitKoreanAndSwitch(() {
      switch (_mode) {
        case KeyboardMode.number:
          _mode = KeyboardMode.korean;
        case KeyboardMode.korean:
          _mode = KeyboardMode.english;
        case KeyboardMode.english:
          _mode = KeyboardMode.symbol;
        case KeyboardMode.symbol:
          _mode = KeyboardMode.number;
        case KeyboardMode.emoji:
          _mode = _modeBeforeEmoji;
      }
    });
  }

  void _setMode(KeyboardMode m) {
    setState(() => _mode = m);
    if (m != KeyboardMode.emoji) {
      _saveInt('lastKeyboardMode', m.index);
    }
  }

  void _onLangToggle() {
    if (_mode == KeyboardMode.emoji) {
      _lastKey = null;
      _tapCount = 0;
      _setMode(_modeBeforeEmoji);
      return;
    }
    _commitKoreanAndSwitch(() {
      _mode = _mode == KeyboardMode.korean
          ? KeyboardMode.english
          : KeyboardMode.korean;
      _modeBeforeEmoji = _mode;
    });
  }

  void _onSwitchToNumber() {
    if (_mode == KeyboardMode.emoji) {
      _lastKey = null;
      _tapCount = 0;
      _setMode(_modeBeforeEmoji);
      return;
    }
    _commitKoreanAndSwitch(() {
      if (_mode == KeyboardMode.number || _mode == KeyboardMode.symbol) {
        _mode = _modeBeforeEmoji;
      } else {
        _modeBeforeEmoji = _mode;
        _mode = KeyboardMode.number;
      }
    });
  }

  void _onCaps() => setState(() => _capsLock = !_capsLock);

  /// 쌍 버튼: 현재 조합 중인 자음이 있으면 즉시 쌍자음으로 업그레이드,
  /// 없으면 기존 모드 토글 (다음 자음을 쌍자음으로 입력).
  void _onSsang() {
    final cur = _composer.currentConsonant;
    if (cur.isNotEmpty && _ssangMap.containsKey(cur)) {
      final doubled = _ssangMap[cur]!;
      if (_composer.replaceCurrentConsonant(doubled)) {
        _lastKey = null;
        _tapCount = 0;
        _flushComposer(); // 겹받침 분리로 생긴 pending까지 원자 커밋
        return; // 조합 텍스트만 변경 → 키보드 UI 리빌드 불필요
      }
    }
    setState(() => _ssangMode = !_ssangMode);
  }

  void _toggleEmoji() {
    if (_mode == KeyboardMode.emoji) {
      _lastKey = null;
      _tapCount = 0;
      _setMode(_modeBeforeEmoji);
    } else {
      _commitKoreanAndSwitch(() {
        _modeBeforeEmoji = _mode;
        _mode = KeyboardMode.emoji;
      });
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // 네비게이션 바 높이: IME 컨텍스트에서 viewPadding은 0이므로 네이티브에서 받은 값 사용
    final navBottom = _nativeNavBarHeight;
    return SizedBox(
      height: _keyboardHeight.toDouble(),
      child: Container(
        color: _theme.background,
        child: Column(
          children: [
            // ── 상단 툴바: 이모지 · 클립보드 · 설정 ──────────────────────
            if (!_showingSettings && !_showingClipboard) _buildToolbar(),
            Expanded(
              child: _showingSettings
                  ? _buildSettingsPanel()
                  : _showingClipboard
                  ? _buildClipboardPanel()
                  : Column(
                      children: [
                        if (_mode == KeyboardMode.emoji)
                          Expanded(child: _buildEmojiGrid())
                        else
                          ..._buildMainRows(),
                        _buildBottomRow(),
                      ],
                    ),
            ),
            // 네비게이션 바 영역 (키가 가려지지 않도록 여백 확보)
            if (navBottom > 0)
              Container(height: navBottom, color: Colors.black),
          ],
        ),
      ),
    );
  }

  // ── 상단 툴바 ─────────────────────────────────────────────────────────────

  Widget _buildToolbar() {
    return SizedBox(
      height: 32,
      child: Row(
        children: [
          // ✨ 맞춤법 교정 (문장 다 치고 누르면 커서 앞 문장을 AI로 교정)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _correcting ? null : _runCorrection,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_correcting)
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation(_theme.actionKey),
                      ),
                    )
                  else
                    Icon(
                      Icons.auto_fix_high,
                      size: 16,
                      color: _theme.actionKey,
                    ),
                  const SizedBox(width: 5),
                  Text(
                    '맞춤법 교정',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: _theme.charKeyText.withOpacity(
                        _correcting ? 0.4 : 0.8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 안내 메시지 (교정 완료/오류)
          Expanded(
            child: _correctionMsg == null
                ? const SizedBox.shrink()
                : Text(
                    _correctionMsg!,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: _theme.charKeyText.withOpacity(0.6),
                    ),
                  ),
          ),
          // 설정
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _showingSettings = true),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Icon(
                Icons.settings,
                size: 17,
                color: _theme.charKeyText.withOpacity(0.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Emoji panel ───────────────────────────────────────────────────────────

  Widget _buildEmojiGrid() {
    return Column(
      children: [
        // Category tabs
        SizedBox(
          height: 38,
          child: Row(
            children: List.generate(_emojiTabIcons.length, (i) {
              final selected = i == _emojiCategoryIndex;
              return Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _emojiCategoryIndex = i),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      color: selected
                          ? _theme.charKey.withOpacity(0.5)
                          : Colors.transparent,
                      border: Border(
                        bottom: BorderSide(
                          color: selected
                              ? _theme.actionKey
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      _emojiTabIcons[i],
                      style: const TextStyle(fontSize: 20),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
        // Emoji grid
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(2),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 8,
              childAspectRatio: 1,
            ),
            itemCount: _emojiData[_emojiCategoryIndex].length,
            itemBuilder: (_, i) {
              final emoji = _emojiData[_emojiCategoryIndex][i];
              return GestureDetector(
                onTap: () {
                  _triggerFeedback();
                  _commitText(emoji);
                },
                child: Container(
                  alignment: Alignment.center,
                  child: Text(emoji, style: const TextStyle(fontSize: 22)),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ── Clipboard panel ───────────────────────────────────────────────────────

  Widget _buildClipboardPanel() {
    final reversed = _clipboardHistory.reversed.toList();
    return Column(
      children: [
        // Header
        Container(
          height: 38,
          color: _theme.actionKey.withOpacity(0.15),
          child: Row(
            children: [
              GestureDetector(
                onTap: () => setState(() => _showingClipboard = false),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(
                    Icons.arrow_back,
                    size: 18,
                    color: _theme.charKeyText,
                  ),
                ),
              ),
              Text(
                '클립보드',
                style: TextStyle(
                  color: _theme.charKeyText,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: _clearClipboardHistory,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Icon(
                    Icons.delete_outline,
                    size: 18,
                    color: _theme.charKeyText.withOpacity(0.5),
                  ),
                ),
              ),
            ],
          ),
        ),
        // History list
        Expanded(
          child: reversed.isEmpty
              ? Center(
                  child: Text(
                    '클립보드 기록 없음',
                    style: TextStyle(
                      color: _theme.charKeyText.withOpacity(0.4),
                      fontSize: 13,
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  itemCount: reversed.length,
                  itemBuilder: (_, i) {
                    final item = reversed[i];
                    return GestureDetector(
                      onTap: () {
                        _commitText(item);
                        _triggerFeedback();
                        setState(() => _showingClipboard = false);
                      },
                      child: Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: _theme.charKey,
                          borderRadius: BorderRadius.circular(6),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.08),
                              blurRadius: 2,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Text(
                          item,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _theme.charKeyText,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        _buildBottomRow(),
      ],
    );
  }

  // ── Settings panel ────────────────────────────────────────────────────────

  Widget _settingLabel(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          color: _theme.charKeyText.withOpacity(0.55),
        ),
      ),
    );
  }

  Widget _segmentButton(
    String label,
    int value,
    int current,
    void Function(int) onTap,
  ) {
    final selected = value == current;
    return GestureDetector(
      onTap: () => onTap(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? _theme.actionKey : _theme.charKey,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: _theme.actionKey.withOpacity(0.4),
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: selected ? _theme.actionKeyText : _theme.charKeyText,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsPanel() {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
            child: Row(
              children: [
                IconButton(
                  icon: Icon(
                    Icons.arrow_back,
                    size: 20,
                    color: _theme.actionKeyText,
                  ),
                  onPressed: () => setState(() => _showingSettings = false),
                ),
                Text(
                  '설정',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: _theme.charKeyText,
                  ),
                ),
              ],
            ),
          ),

          // ── 키보드 스킨 ───────────────────────────────────────────────────
          _settingLabel('키보드 스킨'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: List.generate(KeyboardTheme.presets.length, (i) {
                final t = KeyboardTheme.presets[i];
                final selected = i == _themeIndex;
                return GestureDetector(
                  onTap: () {
                    setState(() => _themeIndex = i);
                    _saveInt('theme', i);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 150),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: t.swatch,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? Colors.black54 : Colors.transparent,
                        width: 3,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(selected ? 0.3 : 0.1),
                          blurRadius: selected ? 6 : 2,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: selected
                        ? const Icon(Icons.check, color: Colors.white, size: 18)
                        : null,
                  ),
                );
              }),
            ),
          ),
          const Divider(height: 8),

          // ── 키보드 높이 ───────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '키보드 높이',
                  style: TextStyle(fontSize: 15, color: _theme.charKeyText),
                ),
                Text(
                  '$_keyboardHeight dp',
                  style: TextStyle(
                    fontSize: 13,
                    color: _theme.charKeyText.withOpacity(0.6),
                  ),
                ),
              ],
            ),
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: _theme.actionKey,
              thumbColor: _theme.actionKey,
              inactiveTrackColor: _theme.actionKey.withOpacity(0.2),
              overlayColor: _theme.actionKey.withOpacity(0.1),
            ),
            child: Slider(
              value: _keyboardHeight.toDouble(),
              min: 280,
              max: 440,
              divisions: 8,
              onChanged: (v) {
                setState(() => _keyboardHeight = v.round());
                _saveInt('keyboardHeight', v.round());
                if (!_isPreview) {
                  _channel.invokeMethod('updateKeyboardHeight', {
                    'height': v.round(),
                  });
                }
              },
            ),
          ),
          const Divider(height: 8),

          // ── 숫자행 표시 ───────────────────────────────────────────────────
          SwitchListTile(
            dense: true,
            title: Text(
              '숫자행 항상 표시',
              style: TextStyle(fontSize: 15, color: _theme.charKeyText),
            ),
            activeColor: _theme.actionKey,
            value: _showNumberRow,
            onChanged: (v) {
              setState(() => _showNumberRow = v);
              _saveBool('showNumberRow', v);
            },
          ),
          const Divider(height: 8),

          // ── 한영 전환 방식 ────────────────────────────────────────────────
          _settingLabel('한영 전환 방식'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                _segmentButton('탭', 0, _langToggleMode, (v) {
                  setState(() => _langToggleMode = v);
                  _saveInt('langToggleMode', v);
                }),
                const SizedBox(width: 8),
                _segmentButton('길게 누름', 1, _langToggleMode, (v) {
                  setState(() => _langToggleMode = v);
                  _saveInt('langToggleMode', v);
                }),
              ],
            ),
          ),
          const Divider(height: 8),

          // ── 진동 ──────────────────────────────────────────────────────────
          SwitchListTile(
            dense: true,
            title: Text(
              '진동',
              style: TextStyle(fontSize: 15, color: _theme.charKeyText),
            ),
            activeColor: _theme.actionKey,
            value: _hapticEnabled,
            onChanged: (v) {
              setState(() => _hapticEnabled = v);
              _saveBool('haptic', v);
            },
          ),
          if (_hapticEnabled) ...[
            _settingLabel('진동 강도'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  _segmentButton('약', 0, _hapticLevel, (v) {
                    setState(() => _hapticLevel = v);
                    _saveInt('hapticLevel', v);
                  }),
                  const SizedBox(width: 8),
                  _segmentButton('중', 1, _hapticLevel, (v) {
                    setState(() => _hapticLevel = v);
                    _saveInt('hapticLevel', v);
                  }),
                  const SizedBox(width: 8),
                  _segmentButton('강', 2, _hapticLevel, (v) {
                    setState(() => _hapticLevel = v);
                    _saveInt('hapticLevel', v);
                  }),
                ],
              ),
            ),
          ],
          const Divider(height: 8),

          // ── 소리 ──────────────────────────────────────────────────────────
          SwitchListTile(
            dense: true,
            title: Text(
              '키 클릭 소리',
              style: TextStyle(fontSize: 15, color: _theme.charKeyText),
            ),
            activeColor: _theme.actionKey,
            value: _soundEnabled,
            onChanged: (v) {
              setState(() => _soundEnabled = v);
              _saveBool('sound', v);
            },
          ),
          if (_soundEnabled) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '볼륨',
                    style: TextStyle(fontSize: 15, color: _theme.charKeyText),
                  ),
                  Text(
                    '${(_soundVolume * 100).round()}%',
                    style: TextStyle(
                      fontSize: 13,
                      color: _theme.charKeyText.withOpacity(0.6),
                    ),
                  ),
                ],
              ),
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: _theme.actionKey,
                thumbColor: _theme.actionKey,
                inactiveTrackColor: _theme.actionKey.withOpacity(0.2),
                overlayColor: _theme.actionKey.withOpacity(0.1),
              ),
              child: Slider(
                value: _soundVolume,
                onChanged: (v) {
                  setState(() => _soundVolume = v);
                  _saveDouble('soundVolume', v);
                },
              ),
            ),
            _settingLabel('소리 테마'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  _segmentButton('기본', 0, _soundTheme, (v) {
                    setState(() => _soundTheme = v);
                    _saveInt('soundTheme', v);
                  }),
                  const SizedBox(width: 8),
                  _segmentButton('타자기', 1, _soundTheme, (v) {
                    setState(() => _soundTheme = v);
                    _saveInt('soundTheme', v);
                  }),
                  const SizedBox(width: 8),
                  _segmentButton('부드러움', 2, _soundTheme, (v) {
                    setState(() => _soundTheme = v);
                    _saveInt('soundTheme', v);
                  }),
                ],
              ),
            ),
          ],
          const Divider(height: 8),

          // ── 키보드 레이아웃 ──────────────────────────────────────────────
          _settingLabel('키보드 레이아웃'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                _segmentButton('일반', 0, _layoutType == 'standard' ? 0 : 1, (v) {
                  setState(() => _layoutType = v == 0 ? 'standard' : 'full');
                  _saveString('layoutType', v == 0 ? 'standard' : 'full');
                }),
                const SizedBox(width: 8),
                _segmentButton('두벌식 풀', 1, _layoutType == 'standard' ? 0 : 1, (
                  v,
                ) {
                  setState(() => _layoutType = v == 0 ? 'standard' : 'full');
                  _saveString('layoutType', v == 0 ? 'standard' : 'full');
                }),
              ],
            ),
          ),
          const Divider(height: 8),

          // ── 일반 레이아웃 연타 업그레이드 ─────────────────────────────────
          SwitchListTile(
            dense: true,
            title: Text(
              '연타 업그레이드(획/된소리)',
              style: TextStyle(fontSize: 15, color: _theme.charKeyText),
            ),
            subtitle: Text(
              '빠른 타건 시 오입력이 있으면 꺼두세요',
              style: TextStyle(
                fontSize: 12,
                color: _theme.charKeyText.withOpacity(0.6),
              ),
            ),
            activeColor: _theme.actionKey,
            value: _multiTapUpgradeEnabled,
            onChanged: (v) {
              setState(() => _multiTapUpgradeEnabled = v);
              _saveBool('multiTapUpgradeEnabled', v);
            },
          ),
          const Divider(height: 8),

          // ── AI 맞춤법 교정 ────────────────────────────────────────────────
          _settingLabel('AI 맞춤법 교정'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              _onDeviceStatusLabel(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _theme.charKeyText.withOpacity(0.8),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
            child: Text(
              '상단 "맞춤법 교정" 버튼은 키를 넣지 않아도 바로 동작합니다. '
              '여기에 본인 OpenAI 키를 넣으면 내 계정으로 직접 교정합니다(선택). '
              '키는 이 기기에만 저장됩니다.',
              style: TextStyle(
                fontSize: 11.5,
                color: _theme.charKeyText.withOpacity(0.55),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: TextField(
              controller: _keyCtrl,
              obscureText: !_keyVisible,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(fontSize: 13, color: _theme.charKeyText),
              decoration: InputDecoration(
                hintText: 'sk-...',
                hintStyle: TextStyle(
                  color: _theme.charKeyText.withOpacity(0.3),
                ),
                isDense: true,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  icon: Icon(
                    _keyVisible ? Icons.visibility_off : Icons.visibility,
                    size: 18,
                    color: _theme.charKeyText.withOpacity(0.5),
                  ),
                  onPressed: () => setState(() => _keyVisible = !_keyVisible),
                ),
              ),
              onChanged: (v) {
                _openaiKey = v.trim();
                _saveString('openaiApiKey', _openaiKey);
              },
            ),
          ),
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  // ── Keyboard rows ─────────────────────────────────────────────────────────

  List<Widget> _buildMainRows() {
    final rows = switch (_mode) {
      KeyboardMode.number => _numberRows,
      KeyboardMode.korean =>
        _layoutType == 'full' ? _koreanFullRows : _koreanRows,
      KeyboardMode.english => _englishRows,
      KeyboardMode.symbol => _symbolRows,
      KeyboardMode.emoji =>
        _layoutType == 'full' ? _koreanFullRows : _koreanRows,
    };
    // 한글 자모는 획이 굵고 판별이 중요하므로 크게. 5키 레이아웃은 키 폭이
    // 넓으므로 더 키우고, 풀키보드(10키)는 폭에 맞춰 조금 작게.
    final isKorean = _mode == KeyboardMode.korean;
    final keyFont = isKorean ? (_layoutType == 'full' ? 23.0 : 30.0) : 20.0;

    return [
      // 숫자행 (숫자 모드에선 중복이므로 제외)
      if (_showNumberRow &&
          _mode != KeyboardMode.number &&
          _mode != KeyboardMode.symbol)
        Expanded(
          child: _KeyRow(
            keys: _numberRow,
            caps: false,
            bold: false,
            onKey: _onKey,
            onKeyDown: _triggerFeedback,
            theme: _theme,
            showPopup: _isPreview,
            animate: true,
            fontSize: 18,
          ),
        ),
      ...rows.map(
        (row) => Expanded(
          child: _KeyRow(
            keys: row,
            caps: _capsLock && _mode == KeyboardMode.english,
            bold: isKorean,
            onKey: _onKey,
            onKeyDown: _triggerFeedback,
            theme: _theme,
            showPopup: _isPreview,
            animate: true,
            fontSize: keyFont,
          ),
        ),
      ),
    ];
  }

  Widget _buildEnterIcon() {
    // imeAction: 0=UNSPECIFIED, 1=NONE → 줄바꿈, 2=GO, 3=SEARCH, 4=SEND, 5=NEXT, 6=DONE
    switch (_imeAction) {
      case 4: // SEND
        return Icon(Icons.send, size: 20, color: _theme.actionKeyText);
      case 3: // SEARCH
        return Icon(Icons.search, size: 22, color: _theme.actionKeyText);
      case 2: // GO
        return Icon(Icons.arrow_forward, size: 22, color: _theme.actionKeyText);
      case 5: // NEXT
        return Icon(
          Icons.arrow_downward,
          size: 22,
          color: _theme.actionKeyText,
        );
      case 6: // DONE
        return Icon(Icons.check, size: 22, color: _theme.actionKeyText);
      default: // 0, 1 → 줄바꿈
        return Icon(
          Icons.keyboard_return,
          size: 22,
          color: _theme.actionKeyText,
        );
    }
  }

  Widget _buildBottomRow() {
    final isKorean = _mode == KeyboardMode.korean;
    final isEnglish = _mode == KeyboardMode.english;
    final isSymbol = _mode == KeyboardMode.symbol;
    final isNumber = _mode == KeyboardMode.number;
    final isEmoji = _mode == KeyboardMode.emoji;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          // 한/영 전환 키
          _ActionKey(
            nowMs: _nowMs,
            onTap: _onLangToggle,
            onTapDown: _triggerFeedback,
            theme: _theme,
            flex: 2,
            active: isKorean,
            child: Text(
              isKorean ? '한' : 'EN',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: _theme.actionKeyText,
              ),
            ),
          ),
          // 숫자/기호 전환 키
          _ActionKey(
            nowMs: _nowMs,
            onTap: _onSwitchToNumber,
            onLongPress: (isNumber || isSymbol)
                ? () => _commitKoreanAndSwitch(() {
                    _mode = isNumber
                        ? KeyboardMode.symbol
                        : KeyboardMode.number;
                  })
                : null,
            onTapDown: _triggerFeedback,
            theme: _theme,
            flex: 2,
            active: isNumber || isSymbol,
            child: Text(
              (isNumber || isSymbol) ? '가/a' : '123',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: _theme.actionKeyText,
              ),
            ),
          ),
          // 쌍자음(한국어) / 대문자(영어) / ABC(기호) / 빈칸(그 외)
          _ActionKey(
            nowMs: _nowMs,
            onTap: isKorean
                ? _onSsang
                : isEnglish
                ? _onCaps
                : isSymbol
                ? () => _setMode(KeyboardMode.english)
                : () {},
            onTapDown: (isKorean || isEnglish || isSymbol)
                ? _triggerFeedback
                : () {},
            theme: _theme,
            flex: 2,
            active: isKorean
                ? _ssangMode
                : isEnglish
                ? _capsLock
                : false,
            animate: true,
            child: isKorean
                ? Text(
                    '쌍',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: _theme.actionKeyText,
                    ),
                  )
                : isEnglish
                ? Icon(
                    Icons.keyboard_capslock,
                    size: 22,
                    color: _theme.actionKeyText,
                  )
                : isSymbol
                ? Text(
                    'ABC',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: _theme.actionKeyText,
                    ),
                  )
                : const SizedBox(),
          ),
          _ActionKey(
            nowMs: _nowMs,
            onTap: () => _onKey(' '),
            onTapDown: _triggerFeedback,
            theme: _theme,
            flex: 4,
            animate: true,
            child: const Text(' ', style: TextStyle(fontSize: 14)),
          ),
          _ActionKey(
            nowMs: _nowMs,
            onTap: _toggleEmoji,
            onTapDown: _triggerFeedback,
            theme: _theme,
            flex: 1,
            active: isEmoji,
            animate: true,
            child: Text(
              isEmoji ? '⌨️' : '😊',
              style: const TextStyle(fontSize: 18),
            ),
          ),
          _ActionKey(
            nowMs: _nowMs,
            onTap: _sendAction,
            onTapDown: _triggerFeedback,
            theme: _theme,
            flex: 2,
            animate: true,
            child: _buildEnterIcon(),
          ),
          _ActionKey(
            nowMs: _nowMs,
            onTap: _onDelete,
            onTapDown: _triggerFeedback,
            theme: _theme,
            flex: 2,
            repeatOnHold: true,
            animate: true,
            child: Icon(
              Icons.backspace_outlined,
              size: 22,
              color: _theme.actionKeyText,
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _correctionMsgTimer?.cancel();
    _keyCtrl.dispose();
    super.dispose();
  }
}

// ── Reusable widgets ───────────────────────────────────────────────────────────

class _KeyRow extends StatelessWidget {
  final List<String> keys;
  final bool caps;
  final bool bold;
  final void Function(String) onKey;
  final VoidCallback onKeyDown;
  final KeyboardTheme theme;
  final bool showPopup;
  final bool animate;
  final double fontSize;

  const _KeyRow({
    required this.keys,
    required this.caps,
    required this.onKey,
    required this.onKeyDown,
    required this.theme,
    this.bold = false,
    this.showPopup = false,
    this.animate = true,
    this.fontSize = 19,
  });

  @override
  Widget build(BuildContext context) {
    // 키가 많을수록 가로 패딩 축소 (영문 10개 → 1.5px, 한글 5개 → 3px)
    final keyPad = keys.length >= 8 ? 1.5 : 3.0;
    return Padding(
      // 세로 여백은 각 키 내부(터치 영역 안)로 옮겨 행 사이에 터치가
      // 씹히는 데드존이 생기지 않게 한다.
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: keys
            .map(
              (k) => Expanded(
                child: _CharKey(
                  label: caps ? k.toUpperCase() : k,
                  onTap: () => onKey(k),
                  onTapDown: onKeyDown,
                  theme: theme,
                  bold: bold,
                  horizontalPad: keyPad,
                  showPopup: showPopup,
                  animate: animate,
                  fontSize: fontSize,
                ),
              ),
            )
            .toList(),
      ),
    );
  }
}

class _CharKey extends StatefulWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback onTapDown;
  final KeyboardTheme theme;
  final bool bold;
  final double horizontalPad;
  final bool showPopup;
  final bool animate;
  final double fontSize;

  const _CharKey({
    required this.label,
    required this.onTap,
    required this.onTapDown,
    required this.theme,
    this.bold = false,
    this.horizontalPad = 3,
    this.showPopup = false,
    this.animate = true,
    this.fontSize = 19,
  });

  @override
  State<_CharKey> createState() => _CharKeyState();
}

class _CharKeyState extends State<_CharKey>
    with SingleTickerProviderStateMixin {
  OverlayEntry? _popupEntry;
  late final AnimationController _ctrl;
  late final CurvedAnimation _curve;
  Offset? _downPos; // 터치 시작 위치 (슬라이드 감지)
  bool _cancelled = false; // 슬라이드로 취소됨
  int? _activePointer; // 한 키에서 동시에 들어온 추가 포인터의 중복 입력 방지

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 25),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _curve = CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _curve.dispose();
    _ctrl.dispose();
    _popupEntry?.remove();
    super.dispose();
  }

  void _showPopup() {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final overlay = Overlay.of(context);
    final pos = box.localToGlobal(Offset.zero);
    final sz = box.size;
    final popupTop = (pos.dy - 66).clamp(4.0, double.infinity);
    _popupEntry = OverlayEntry(
      builder: (_) => IgnorePointer(
        child: Positioned(
          left: pos.dx - 6,
          top: popupTop,
          width: sz.width + 12,
          height: 62,
          child: Material(
            color: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    _shade(widget.theme.charKey, 0.05),
                    widget.theme.charKey,
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: _edgeColor(widget.theme.charKey),
                    offset: const Offset(0, 3),
                    blurRadius: 0,
                  ),
                  const BoxShadow(
                    color: Color(0x59000000),
                    blurRadius: 12,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                widget.label,
                style: TextStyle(
                  fontSize: widget.fontSize * 1.35,
                  height: 1.0,
                  color: widget.theme.charKeyText,
                  fontWeight: widget.bold ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_popupEntry!);
  }

  void _hidePopup() {
    _popupEntry?.remove();
    _popupEntry = null;
  }

  @override
  Widget build(BuildContext context) {
    // 패딩이 Listener 바깥에 있으면 키 사이 간격이 터치 불가 영역이 되어
    // 빠른 입력에서 경계를 누른 글자가 통째로 씹힌다. Listener가 셀 전체를
    // 덮고, 간격은 내부 패딩으로만 시각적으로 유지한다.
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        // 한 번 누른 키가 아직 떼어지지 않았는데 동일 영역으로 추가 down이
        // 들어오는 기기가 있다. 첫 포인터만 입력으로 인정해 두 글자 입력을 막는다.
        if (_activePointer != null) return;
        _activePointer = e.pointer;
        _downPos = e.localPosition;
        _cancelled = false;
        widget.onTapDown();
        widget.onTap();
        if (widget.animate) _ctrl.forward();
        if (widget.showPopup) _showPopup();
      },
      onPointerMove: (e) {
        if (e.pointer != _activePointer) return;
        // 터치가 키 영역 밖으로 많이 벗어나면 팝업 숨김 (시각적 피드백)
        if (_downPos != null && !_cancelled) {
          final dx = (e.localPosition.dx - _downPos!.dx).abs();
          final dy = (e.localPosition.dy - _downPos!.dy).abs();
          if (dx > 30 || dy > 30) {
            _cancelled = true;
            if (widget.showPopup) _hidePopup();
          }
        }
      },
      onPointerUp: (e) {
        if (e.pointer != _activePointer) return;
        _activePointer = null;
        _downPos = null;
        if (widget.animate) _ctrl.reverse();
        if (widget.showPopup) _hidePopup();
      },
      onPointerCancel: (e) {
        if (e.pointer != _activePointer) return;
        _activePointer = null;
        _downPos = null;
        if (widget.animate) _ctrl.reverse();
        if (widget.showPopup) _hidePopup();
      },
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: widget.horizontalPad,
          vertical: 3,
        ),
        child: RepaintBoundary(
          // 각 키 애니메이션이 키보드 전체를 repaint하지 않도록 격리
          child: AnimatedBuilder(
            animation: _curve,
            builder: (ctx, child) {
              final t = _curve.value;
              final tC = t.clamp(0.0, 1.0);
              final face = Color.lerp(
                widget.theme.charKey,
                widget.theme.charKeyPressed,
                tC,
              )!;
              return Transform(
                // 옆면 두께만큼 키가 실제로 내려앉는다
                transform: Matrix4.identity()
                  ..translate(0.0, _kKeyDepth * tC)
                  ..scale(1.0 - 0.02 * t),
                alignment: Alignment.center,
                child: DecoratedBox(
                  decoration: _keyCapDecoration(face, tC),
                  child: SizedBox.expand(child: Center(child: child)),
                ),
              );
            },
            child: Text(
              widget.label,
              style: TextStyle(
                fontSize: widget.fontSize,
                height: 1.0,
                color: widget.theme.charKeyText,
                fontWeight: widget.bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ), // RepaintBoundary 닫기
      ), // Padding 닫기
    );
  }
}

class _ActionKey extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final VoidCallback onTapDown;
  final KeyboardTheme theme;
  final int flex;
  final bool active;
  final bool repeatOnHold;
  final VoidCallback? onLongPress;
  final bool animate;
  final int Function()? nowMs; // 테스트 주입용 시계 (바운스 가드)

  const _ActionKey({
    required this.child,
    required this.onTap,
    required this.onTapDown,
    required this.theme,
    this.flex = 1,
    this.active = false,
    this.repeatOnHold = false,
    this.onLongPress,
    this.animate = true,
    this.nowMs,
  });

  @override
  State<_ActionKey> createState() => _ActionKeyState();
}

class _ActionKeyState extends State<_ActionKey>
    with SingleTickerProviderStateMixin {
  bool _repeatFired = false; // repeat이 실제로 발동됐는지 추적
  Timer? _repeatTimer;
  Timer? _longPressTimer;    // onLongPress 지원 키용 (500ms)
  bool _longPressFired = false;
  // down에서 이미 onTap을 실행했는지. 모드 전환 키는 down 실행 직후 같은
  // 자리의 위젯이 onLongPress 지원 키로 바뀌므로, 이 가드가 없으면 up에서
  // 한 번 더 실행되어 전환이 즉시 되돌아간다 (123 전환 안 되던 버그).
  bool _firedOnDown = false;
  late final AnimationController _ctrl;
  late final CurvedAnimation _curve;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 25),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _curve = CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _curve.dispose();
    _ctrl.dispose();
    _repeatTimer?.cancel();
    _holdTimer?.cancel();
    _longPressTimer?.cancel();
    super.dispose();
  }

  int _repeatCount = 0;
  Timer? _holdTimer; // longPress 대기 타이머 (200ms)

  // 터치 패널 바운스로 탭 제스처가 통째로 중복 보고되는 것을 막는다.
  // (백스페이스 가속 반복은 자체 타이머라 이 가드의 영향을 받지 않음)
  int _lastDownMs = 0;
  bool _ignoringTap = false;

  bool _bounceGuard() {
    final now =
        widget.nowMs?.call() ?? DateTime.now().millisecondsSinceEpoch;
    if (now - _lastDownMs < _kKeyBounceMs) {
      _ignoringTap = true;
      return true;
    }
    _lastDownMs = now;
    _ignoringTap = false;
    return false;
  }

  bool _consumeIgnoredTap() {
    if (_ignoringTap) {
      _ignoringTap = false;
      return true;
    }
    return false;
  }

  void _startHoldTimer() {
    _holdTimer?.cancel();
    _holdTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) _startRepeat();
    });
  }

  void _startRepeat() {
    if (_repeatFired) return;
    _repeatFired = true;
    _repeatCount = 0;
    widget.onTap();
    _scheduleNextRepeat();
  }

  void _scheduleNextRepeat() {
    if (!mounted) return;
    _repeatCount++;
    // 가속 삭제: 처음 느리다가 점점 빨라짐
    // 1~5회: 70ms, 6~15회: 40ms, 16회~: 20ms
    final delay = _repeatCount <= 5
        ? 70
        : _repeatCount <= 15
        ? 40
        : 20;
    _repeatTimer = Timer(Duration(milliseconds: delay), () {
      if (!mounted) return;
      widget.onTapDown();
      widget.onTap();
      _scheduleNextRepeat();
    });
  }

  void _cancelRepeat() {
    _holdTimer?.cancel();
    _holdTimer = null;
    _repeatTimer?.cancel();
    _repeatTimer = null;
    _repeatCount = 0;
  }

  Color _bgColor(double tC) {
    final base = widget.active
        ? widget.theme.activeKey
        : widget.theme.actionKey;
    final pressed = widget.active
        ? widget.theme.activePressedKey
        : widget.theme.actionKeyPressed;
    return Color.lerp(base, pressed, tC)!;
  }

  @override
  Widget build(BuildContext context) {
    // _CharKey와 동일하게, 간격은 GestureDetector 안쪽 패딩으로 유지해
    // 키 사이에 터치 데드존이 생기지 않게 한다.
    return Expanded(
      flex: widget.flex,
      // GestureDetector의 탭 판정은 손가락이 조금만 미끄러져도 onTapCancel로
      // 빠져 입력이 통째로 사라진다 — 백스페이스가 간헐적으로 안 지워지던
      // 원인. _CharKey처럼 원시 Listener를 써서 포인터가 닿으면 반드시
      // 동작하게 하고, 삭제는 누르는 즉시 1회 실행한다.
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          if (_bounceGuard()) return;
          widget.onTapDown();
          if (widget.animate) _ctrl.forward();
          if (widget.repeatOnHold) {
            // 눌림 즉시 1회 삭제(유실 방지·즉각 반응) + 200ms 홀드 시 반복
            _repeatFired = false;
            _firedOnDown = true;
            widget.onTap();
            _startHoldTimer();
          } else if (widget.onLongPress == null) {
            // 길게누름/반복 없는 일반 키: 즉시 실행
            _firedOnDown = true;
            widget.onTap();
          } else {
            _firedOnDown = false;
            // 길게누름 키: 500ms 내에 떼면 탭, 넘기면 onLongPress
            _longPressFired = false;
            _longPressTimer?.cancel();
            _longPressTimer = Timer(const Duration(milliseconds: 500), () {
              if (!mounted) return;
              _longPressFired = true;
              widget.onLongPress!();
            });
          }
        },
        onPointerUp: (_) {
          if (_consumeIgnoredTap()) return;
          if (widget.animate) _ctrl.reverse();
          if (widget.repeatOnHold) {
            _cancelRepeat(); // 삭제는 이미 down에서 실행됨
          } else if (widget.onLongPress != null) {
            _longPressTimer?.cancel();
            _longPressTimer = null;
            if (!_longPressFired && !_firedOnDown) widget.onTap();
            _longPressFired = false;
          }
          _firedOnDown = false;
        },
        onPointerCancel: (_) {
          if (_consumeIgnoredTap()) return;
          if (widget.animate) _ctrl.reverse();
          if (widget.repeatOnHold) _cancelRepeat();
          _longPressTimer?.cancel();
          _longPressTimer = null;
          _longPressFired = false;
          _firedOnDown = false;
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          child: RepaintBoundary(
            // 액션키 애니메이션 격리
            child: AnimatedBuilder(
              animation: _curve,
              builder: (ctx, child) {
                final t = _curve.value;
                final tC = t.clamp(0.0, 1.0);
                return Transform(
                  transform: Matrix4.identity()
                    ..translate(0.0, _kKeyDepth * tC)
                    ..scale(1.0 - 0.02 * t),
                  alignment: Alignment.center,
                  child: DecoratedBox(
                    decoration: _keyCapDecoration(_bgColor(tC), tC),
                    child: SizedBox(height: 56, child: Center(child: child)),
                  ),
                );
              },
              child: DefaultTextStyle(
                style: TextStyle(
                  color: widget.theme.actionKeyText,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
