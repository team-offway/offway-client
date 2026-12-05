import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:offway/core/widgets/dev_screen_preview.dart';
import 'package:offway/core/widgets/wide_screen_frame.dart';

/// 화면 크기·안전 영역을 정해 틀을 띄우고, 안쪽이 보는 값을 돌려준다
Future<({MediaQueryData inner, Rect rect})> _pump(
  WidgetTester tester, {
  required Size size,
  EdgeInsets padding = EdgeInsets.zero,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  late MediaQueryData inner;
  const key = Key('content');
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(size: size, padding: padding, viewPadding: padding),
        child: WideScreenFrame(child: child!),
      ),
      home: Builder(
        builder: (context) {
          inner = MediaQuery.of(context);
          return const SizedBox.expand(key: key);
        },
      ),
    ),
  );
  return (inner: inner, rect: tester.getRect(find.byKey(key)));
}

void main() {
  testWidgets('폰 폭에서는 아무것도 바꾸지 않는다', (tester) async {
    final r = await _pump(
      tester,
      size: const Size(402, 874),
      padding: const EdgeInsets.only(top: 62, bottom: 34),
    );

    expect(r.inner.size.width, 402);
    expect(r.rect.left, 0);
    expect(r.rect.width, 402);
    expect(r.inner.padding.top, 62);
  });

  testWidgets('듀오 외부 화면 — 옆 안전 영역을 빼면 폰 폭이라 그대로 둔다', (tester) async {
    final r = await _pump(
      tester,
      size: const Size(466, 678),
      padding: const EdgeInsets.only(right: 84, bottom: 34),
    );

    expect(r.inner.size.width, 466);
    expect(r.inner.padding.right, 84);
  });

  testWidgets('듀오를 펼쳐 세로로 들면 폭을 다 쓴다', (tester) async {
    final r = await _pump(
      tester,
      size: const Size(669, 951),
      padding: const EdgeInsets.only(top: 82, bottom: 34),
    );

    expect(r.inner.size.width, 669);
    expect(r.rect.width, 669);
  });

  testWidgets('듀오를 펼쳐 가로로 들면 본문을 최대 폭으로 좁혀 가운데에 세운다', (tester) async {
    final r = await _pump(
      tester,
      size: const Size(951, 669),
      padding: const EdgeInsets.only(right: 84, bottom: 34),
    );

    // 안쪽은 좁힌 폭을 화면 크기로 본다 — 폭을 직접 읽는 화면이 넘치지 않게
    expect(r.inner.size.width, kMaxContentWidth);
    expect(r.rect.width, kMaxContentWidth);

    // 가운데는 화면이 아니라 **안전 영역**의 가운데다 — 상태 표시 띠가
    // 오른쪽에만 있어, 화면 가운데로 잡으면 오른쪽 여백만 좁아진다
    const spare = (951 - 84 - kMaxContentWidth) / 2;
    expect(r.rect.left, spare);
    expect(951 - r.rect.right, 84 + spare);

    // 좌우 안전 영역은 틀이 이미 비웠다 — 안쪽이 또 비우지 않는다
    expect(r.inner.padding.left, 0);
    expect(r.inner.padding.right, 0);
    // 위아래는 그대로 넘긴다
    expect(r.inner.padding.bottom, 34);
  });

  group('DevScreenPreview.parse', () {
    test('크기와 안전 영역을 읽는다', () {
      final spec = DevScreenPreview.parse('951x669,r84,b34')!;
      expect(spec.size, const Size(951, 669));
      expect(spec.padding, const EdgeInsets.only(right: 84, bottom: 34));
    });

    test('스위치가 없거나 형식이 틀리면 끈다', () {
      expect(DevScreenPreview.parse(''), isNull);
      expect(DevScreenPreview.parse('951'), isNull);
      expect(DevScreenPreview.parse('951x669,x10'), isNull);
      expect(DevScreenPreview.parse('0x669'), isNull);
    });
  });
}
