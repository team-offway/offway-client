import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offway/core/theme/app_theme.dart';
import 'package:offway/features/course_wizard/presentation/random_region_screen.dart';
import 'package:offway/features/course_wizard/application/wizard_recommend_provider.dart';

/// 랜덤 지역 선택 화면 — 후보만 칩으로 놓고, 핀을 꾹 눌렀다 떼면 한 곳에 내려앉는다.
void main() {
  final candidates = <Map<String, dynamic>>[
    {'id': '1', 'name': '정선군', 'sido': '강원특별자치도', 'intro': '정선 아리랑의 고장'},
    {'id': '2', 'name': '완도군', 'sido': '전남광주통합특별시'},
    {'id': '3', 'name': '고성군', 'sido': '경상남도'},
  ];

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          wizardCandidatesProvider.overrideWith((ref) async => candidates),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RandomRegionScreen(),
        ),
      ),
    );
    // 핀이 계속 도는 화면이라 settle을 기다릴 수 없다 — 프레임을 몇 번만 민다
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('후보 지역이 접미 없는 칩으로 놓이고 툴팁이 뜬다', (tester) async {
    await pump(tester);

    expect(find.text('랜덤 지역 선택'), findsOneWidget);
    expect(find.text('정선'), findsOneWidget);
    expect(find.text('완도'), findsOneWidget);
    expect(find.text('고성'), findsOneWidget);
    expect(find.text('핀을 꾹 눌러 던져보세요'), findsOneWidget);
  });

  testWidgets('톡 치면 아무 일도 없다 — 툴팁이 그대로다', (tester) async {
    await pump(tester);

    await tester.tap(find.bySemanticsLabel('핀. 꾹 눌렀다 떼면 지역을 랜덤으로 고릅니다'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('핀을 꾹 눌러 던져보세요'), findsOneWidget);
    expect(find.textContaining('다녀오'), findsNothing);
  });

  testWidgets('꾹 눌렀다 떼면 날아가 한 곳에 내려앉고 결과 모달이 뜬다', (tester) async {
    await pump(tester);

    final gesture = await tester.startGesture(
      tester.getCenter(find.bySemanticsLabel('핀. 꾹 눌렀다 떼면 지역을 랜덤으로 고릅니다')),
    );
    await tester.pump(const Duration(milliseconds: 400));
    // 조준 중에는 툴팁이 사라진다
    expect(find.text('핀을 꾹 눌러 던져보세요'), findsNothing);
    await gesture.up();

    // 비행 약 5초(±0.5) + 줌인 2초. 프레임 밖에서 시작한 애니메이션은 첫
    // 프레임에서 시각을 잡으므로, 시작 프레임을 한 번 밀고 나서 시간을 보낸다
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 6200));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 2200));
    await tester.pump();

    expect(find.text('이번 여행지는'), findsOneWidget);
    // '정선으로'·'완도로' — 조사가 갈리므로 공통 꼬리로 찾는다
    expect(find.textContaining('로 떠나기'), findsOneWidget);
    expect(find.text('다시 던지기'), findsOneWidget);
    expect(find.text('여행지 목록으로 돌아가기'), findsOneWidget);
  });

  testWidgets('i를 누르면 안내가 뜬다', (tester) async {
    await pump(tester);

    await tester.tap(find.bySemanticsLabel('어떤 지역이 나오는지 안내'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('어떤 지역이 나오나요?'), findsOneWidget);
  });

  testWidgets('핀은 60이고 돌아가는 건 원 전체다 (시안 노트)', (tester) async {
    await pump(tester);
    const pin = '핀. 꾹 눌렀다 떼면 지역을 랜덤으로 고릅니다';
    expect(tester.getSize(find.bySemanticsLabel(pin)), const Size(60, 60));

    // 회전(Transform)이 원(DecoratedBox) 바깥에 있어야 원째 돈다 — 예전엔
    // 원은 두고 안의 비행기만 돌아 어색했다
    final circle = find.descendant(
      of: find.bySemanticsLabel(pin),
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            (w.decoration as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    expect(circle, findsOneWidget);
    expect(
      find.ancestor(of: circle, matching: find.byType(Transform)),
      findsWidgets,
    );
  });

  testWidgets('핀이 도는 동안 지도와 비행기를 다시 만들지 않는다', (tester) async {
    // 핀은 대기 중 쉬지 않고 돈다(`_spin..repeat()`). 그 회전을 보드 전체에서
    // 들으면 지도 SVG 세 장과 칩 전부가 **매 프레임** 다시 만들어진다 —
    // 화면을 켜 두기만 해도 초당 60번이다(#312).
    //
    // 회전은 핀만 듣고, 그림들은 재사용되어야 한다. 위젯 인스턴스가 그대로인지로
    // 확인한다 — 인라인으로 되돌리면 프레임마다 새 인스턴스가 나와 깨진다
    await pump(tester);

    List<Widget> pictures() =>
        tester.widgetList(find.byType(SvgPicture)).toList(growable: false);

    final before = pictures();
    expect(before, isNotEmpty, reason: '지도 세 장과 핀의 비행기가 있어야 한다');

    // 핀이 여러 바퀴 돌 만큼 프레임을 민다
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }

    final after = pictures();
    expect(after.length, before.length);
    for (var i = 0; i < before.length; i++) {
      expect(
        identical(before[i], after[i]),
        isTrue,
        reason: '회전할 때마다 그림을 새로 만들고 있다 — AnimatedBuilder 범위를 확인할 것',
      );
    }
  });
}
