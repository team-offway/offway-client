import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 개발용 — 다른 화면 크기·안전 영역을 **지금 기기 안에 축소해서** 그려 본다.
///
/// 아이폰 듀오의 펼친 화면(951×669, 오른쪽 84)처럼 손에 없는 크기를 볼 때
/// 쓴다(#433). 앱은 그 크기의 화면에 떠 있다고 믿고 그리고, 결과만 기기에
/// 맞게 줄여 보여 준다 — 글자는 작아지지만 **배치는 실제와 같다.**
///
/// `--dart-define=PREVIEW_SCREEN=951x669,r84,b34`
///
/// 크기 뒤에 안전 영역을 `l`·`t`·`r`·`b` 로 붙인다(생략하면 0). 디버그
/// 빌드에서만 듣는다 — 릴리스에 섞여도 아무 일도 하지 않는다
class DevScreenPreview extends StatelessWidget {
  const DevScreenPreview({super.key, required this.child});

  final Widget child;

  static const _raw = String.fromEnvironment('PREVIEW_SCREEN');

  /// 지정한 화면. 스위치가 없거나 형식이 틀리면 null — 그때는 그대로 그린다
  @visibleForTesting
  static ({Size size, EdgeInsets padding})? parse(String raw) {
    if (raw.isEmpty) return null;
    final parts = raw.split(',');
    final wh = parts.first.split('x');
    if (wh.length != 2) return null;
    final w = double.tryParse(wh[0]);
    final h = double.tryParse(wh[1]);
    if (w == null || h == null || w <= 0 || h <= 0) return null;

    var l = 0.0, t = 0.0, r = 0.0, b = 0.0;
    for (final part in parts.skip(1)) {
      if (part.length < 2) return null;
      final value = double.tryParse(part.substring(1));
      if (value == null) return null;
      switch (part[0]) {
        case 'l':
          l = value;
        case 't':
          t = value;
        case 'r':
          r = value;
        case 'b':
          b = value;
        default:
          return null;
      }
    }
    return (size: Size(w, h), padding: EdgeInsets.fromLTRB(l, t, r, b));
  }

  @override
  Widget build(BuildContext context) {
    final spec = kDebugMode ? parse(_raw) : null;
    if (spec == null) return child;

    return ColoredBox(
      color: Colors.black,
      // 진짜 기기의 안전 영역은 비워 둔다 — 상태 표시에 가려지면 못 본다
      child: Padding(
        padding: MediaQuery.paddingOf(context),
        child: Center(
          child: FittedBox(
            child: SizedBox.fromSize(
              size: spec.size,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  size: spec.size,
                  padding: spec.padding,
                  viewPadding: spec.padding,
                  viewInsets: EdgeInsets.zero,
                ),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
