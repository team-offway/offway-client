import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offway/core/theme/app_theme.dart';
import 'package:offway/core/widgets/curated_link_card.dart';
import 'package:offway/core/widgets/curated_link_section.dart';
import 'package:offway/features/policy/data/policy_repository.dart';
import 'package:offway/features/policy/presentation/region_benefit_card.dart';
import 'package:offway/features/region/presentation/region_detail_screen.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/fake_url_launcher.dart';
import 'package:offway/features/region/application/region_detail_provider.dart';

/// 서버가 고른 외부 링크 (core #350) — 파싱 규칙과 접힘 규칙을 고정한다.
///
/// `description`·`thumbnailUrl`은 **null로 올 수 있고 키는 사라지지 않는다**는
/// 것이 서버와의 약속이다. 그 자리를 접는지, 없는 응답에서 섹션째 접히는지를
/// 본다 — 빈 섹션이 화면 끝에 붙으면 고장난 것처럼 보인다.
void main() {
  /// 실제 응답 한 건 (`/api/v1/home`에서 실측)
  Map<String, dynamic> link({
    Object? title = '코레일 승차권 예매',
    Object? chipText = '기차표 예매',
    Object? linkUrl = 'https://www.letskorail.com',
    Object? description = '한국철도공사 공식 예매.',
    Object? thumbnailUrl,
  }) => {
    'id': 3,
    'title': title,
    'chipText': chipText,
    'linkUrl': linkUrl,
    'description': description,
    'thumbnailUrl': thumbnailUrl,
  };

  Future<void> pumpSection(WidgetTester tester, List<CuratedLink> links) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: ListView(children: [CuratedLinkSection(links: links)]),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('응답 파싱', () {
    test('키가 없으면 빈 목록이다', () {
      // 옛 서버 응답에는 curatedLinks 자체가 없다 — 터지지 않고 접혀야 한다
      expect(CuratedLink.parseList(null), isEmpty);
      expect(CuratedLink.parseList(const []), isEmpty);
    });

    test('배열이 아닌 값이 와도 화면을 무너뜨리지 않는다', () {
      // 링크는 화면에 덤으로 붙는 자리다 — 이 값 하나 때문에 홈이나
      // 코스가 통째로 못 뜨는 쪽이 훨씬 나쁘다
      expect(CuratedLink.parseList('nope'), isEmpty);
      expect(CuratedLink.parseList(42), isEmpty);
      expect(CuratedLink.parseList(const {'a': 1}), isEmpty);
    });

    test('성하지 않은 항목이 섞여도 나머지를 그린다', () {
      final parsed = CuratedLink.parseList([link(), 'nope', 42, null]);
      expect(parsed, hasLength(1));
    });

    test('description·thumbnailUrl이 null이어도 링크는 산다', () {
      final parsed = CuratedLink.parseList([
        link(description: null, thumbnailUrl: null),
      ]);

      expect(parsed, hasLength(1));
      expect(parsed.single.title, '코레일 승차권 예매');
      expect(parsed.single.description, isNull);
      expect(parsed.single.thumbnailUrl, isNull);
    });

    test('빈 문자열은 없는 것으로 친다', () {
      // 그대로 그리면 자리만 차지하는 빈 줄이 된다
      final parsed = CuratedLink.parseList([
        link(description: '  ', thumbnailUrl: ''),
      ]);

      expect(parsed.single.description, isNull);
      expect(parsed.single.thumbnailUrl, isNull);
    });

    test('제목이나 주소가 비면 그 건을 버린다', () {
      // 누를 데가 없는 줄은 고장으로 읽힌다
      expect(CuratedLink.parseList([link(linkUrl: '')]), isEmpty);
      expect(CuratedLink.parseList([link(title: '')]), isEmpty);
      expect(CuratedLink.parseList([link(linkUrl: null)]), isEmpty);
    });

    test('https가 아닌 주소는 버린다', () {
      // 서버도 저장할 때 막지만(core #350), 웹뷰에 주소를 넘기는 것은 앱이다.
      // 목록에 남겨 두고 누를 때 막으면 눌러도 아무 일이 없는 카드가 된다
      for (final bad in const [
        'http://www.letskorail.com', // 암호화되지 않은 채로 오간다
        'javascript:alert(1)', // 웹뷰에서 열 것이 아니다
        'data:text/html,<h1>x', //
        'www.letskorail.com', // 스킴이 없다
        'https:///path', // 스킴만 맞고 갈 곳이 없다
      ]) {
        expect(
          CuratedLink.parseList([link(linkUrl: bad)]),
          isEmpty,
          reason: '$bad 는 열지 않아야 한다',
        );
      }
    });

    test('대문자 스킴도 https면 받는다', () {
      // Uri가 스킴을 소문자로 정규화한다 — 멀쩡한 주소를 버리지 않는다
      final parsed = CuratedLink.parseList([
        link(linkUrl: 'HTTPS://www.letskorail.com'),
      ]);
      expect(parsed, hasLength(1));
    });

    test('성한 건만 남기고 나머지는 그린다', () {
      final parsed = CuratedLink.parseList([link(), link(title: null)]);
      expect(parsed, hasLength(1));
    });
  });

  group('섹션 그리기', () {
    testWidgets('칩·제목·설명을 함께 보여준다', (tester) async {
      await pumpSection(tester, CuratedLink.parseList([link()]));

      expect(find.text('함께 보면 좋아요'), findsOneWidget);
      expect(find.text('기차표 예매'), findsOneWidget);
      expect(find.text('코레일 승차권 예매'), findsOneWidget);
      expect(find.text('한국철도공사 공식 예매.'), findsOneWidget);
    });

    testWidgets('설명이 없으면 그 줄만 접고 제목은 남긴다', (tester) async {
      await pumpSection(
        tester,
        CuratedLink.parseList([link(description: null)]),
      );

      expect(find.text('코레일 승차권 예매'), findsOneWidget);
      expect(find.text('한국철도공사 공식 예매.'), findsNothing);
    });

    testWidgets('링크가 없으면 제목까지 통째로 접는다', (tester) async {
      await pumpSection(tester, const []);
      expect(find.text('함께 보면 좋아요'), findsNothing);
    });

    testWidgets('바깥으로 나가는 링크임을 읽어 줄 수 있다', (tester) async {
      // 화면 안 이동(쉐브론)과 구분되어야 한다
      final handle = tester.ensureSemantics();
      await pumpSection(tester, CuratedLink.parseList([link()]));

      expect(find.bySemanticsLabel('코레일 승차권 예매 웹사이트 열기'), findsOneWidget);
      handle.dispose();
    });
  });

  group('링크 열기', () {
    testWidgets('카드를 누르면 앱 안 브라우저로 연다', (tester) async {
      // 여행 정보를 하나 더 보려고 앱을 떠날 이유가 없다 — 닫으면
      // 보던 화면으로 돌아온다
      final launcher = FakeUrlLauncher.install();
      await pumpSection(tester, CuratedLink.parseList([link()]));

      await tester.tap(find.text('코레일 승차권 예매'));
      await tester.pumpAndSettle();

      expect(launcher.lastUrl, 'https://www.letskorail.com');
      expect(launcher.lastMode, PreferredLaunchMode.inAppBrowserView);
      expect(launcher.launchCount, 1);
    });

    testWidgets('못 열면 주의 토스트로 알린다', (tester) async {
      final launcher = FakeUrlLauncher.install();
      launcher.succeeds = false;
      await pumpSection(tester, CuratedLink.parseList([link()]));

      await tester.tap(find.text('코레일 승차권 예매'));
      await tester.pumpAndSettle();

      expect(find.text('페이지를 열지 못했어요.'), findsOneWidget);
    });

    testWidgets('플러그인이 예외를 던져도 토스트로 알린다', (tester) async {
      // url_launcher는 실패를 false로도, 예외로도 알린다. 던지는 쪽을
      // 놓치면 화면에 아무 일도 안 일어나 버튼이 고장난 것처럼 보인다
      final launcher = FakeUrlLauncher.install();
      launcher.throws = true;
      await pumpSection(tester, CuratedLink.parseList([link()]));

      await tester.tap(find.text('코레일 승차권 예매'));
      await tester.pumpAndSettle();

      expect(find.text('페이지를 열지 못했어요.'), findsOneWidget);
    });
  });

  group('홈 카드', () {
    testWidgets('그림 아래에 소개·제목·버튼을 쌓는다', (tester) async {
      // 홈은 목록이 아니라 가로로 넘기는 큰 카드다 — 황금연휴 카드와 같은
      // 틀(InfoCard)이라 한 줄로 읽힌다
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SizedBox(
              height: CuratedLinkCard.height,
              child: CuratedLinkCard(
                link: CuratedLink.parseList([link()]).first,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('코레일 승차권 예매'), findsOneWidget);
      expect(find.text('한국철도공사 공식 예매.'), findsOneWidget);
      // 바깥으로 나가는 카드임을 버튼이 말한다
      expect(find.text('웹사이트'), findsOneWidget);
      // 시안 실측 — 255×309 (그림 154 + 캡션)
      final card = tester.getRect(find.byType(CuratedLinkCard));
      expect(card.width, 255);
      expect(card.height, 309);
    });

    testWidgets('그림 아랫단은 DS 이징(0.25, 0.1, 0.25, 1)으로 카드색에 녹는다', (tester) async {
      // 직선으로 두면 위쪽이 급하게 어두워진다 — 시안 Gradient/Solid의 곡선
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: CuratedLinkCard(link: CuratedLink.parseList([link()]).first),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final fade = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((w) => w.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.gradient)
          .whereType<LinearGradient>()
          .firstWhere((g) => g.colors.length > 2);
      expect(fade.colors.first.a, closeTo(0, 0.001));
      expect(fade.colors.last.a, closeTo(1, 0.001));
      // 가운데(t=0.5)는 직선이면 0.5, ease면 그보다 크다(0.8 근처)
      final mid = fade.colors[fade.colors.length ~/ 2].a;
      expect(mid, closeTo(Curves.ease.transform(0.5), 0.01));
      expect(mid, greaterThan(0.7));
      // 페이드 높이 30
      final band = tester.getRect(
        find
            .ancestor(
              of: find.byWidget(
                tester.widget(
                  find.byWidgetPredicate(
                    (w) =>
                        w is DecoratedBox &&
                        w.decoration is BoxDecoration &&
                        (w.decoration as BoxDecoration).gradient == fade,
                  ),
                ),
              ),
              matching: find.byType(Positioned),
            )
            .first,
      );
      expect(band.height, 30);
    });

    testWidgets('소개문이 없으면 제목만 남는다', (tester) async {
      // 서버가 description을 비워 보낼 수 있다 — 그 줄만 접는다
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: SizedBox(
              height: CuratedLinkCard.height,
              child: const CuratedLinkCard(
                link: CuratedLink(
                  title: '코레일 승차권 예매',
                  chipText: '기차표 예매',
                  linkUrl: 'https://www.letskorail.com',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('코레일 승차권 예매'), findsOneWidget);
    });
  });

  group('지역 상세 — 혜택 카드가 그 자리를 쓴다', () {
    // 예전에는 여기에 큐레이션 링크를 그렸다. 그런데 대한민국 구석구석·
    // 국가유산포털은 **모든 지역에 똑같이 붙는 고정 링크**라, 혜택이 없는
    // 지역에서도 혜택이 있다고 말했다. 시안(18761:72093)이 이 자리에
    // 두는 것은 혜택 카드 하나다
    Future<void> pumpRegion(
      WidgetTester tester, {
      Map<String, dynamic>? benefit,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            policyDetailProvider(3).overrideWith(
              (ref) async => {
                'id': 3,
                'name': '숙박세일페스타',
                'benefitDetail': '인구감소지역 숙박 예약 시 숙박비 할인 쿠폰 지급',
              },
            ),
            regionDetailProvider('정선').overrideWith(
              (ref) async => {
                'id': '정선',
                'name': '정선 · 강원',
                'photos': const <String>[],
                'highlightSpots': const <Map<String, dynamic>>[],
                'benefit': benefit,
              },
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const RegionDetailScreen(regionId: '정선'),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('혜택이 있으면 그 혜택 하나를 마무리 안내 앞에 그린다', (tester) async {
      await pumpRegion(tester, benefit: const {'text': '숙박 할인', 'policyId': 3});

      await tester.scrollUntilVisible(
        find.text('이 지역에서 누릴 수 있는 혜택'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      // 정책 이름과 설명은 정책 상세에서 받아 채운다
      expect(find.text('숙박세일페스타'), findsOneWidget);
      expect(find.text('인구감소지역 숙박 예약 시 숙박비 할인 쿠폰 지급'), findsOneWidget);
      // 화면을 맺는 말은 그대로 끝에 남는다
      await tester.scrollUntilVisible(
        find.text('아직 발견할 매력이 많은 지역이에요'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
    });

    testWidgets('혜택이 없으면 섹션째 없다 — 없는 혜택을 있다고 말하지 않는다', (tester) async {
      await pumpRegion(tester);

      expect(find.text('이 지역에서 누릴 수 있는 혜택'), findsNothing);
      expect(find.byType(RegionBenefitCard), findsNothing);
    });

    testWidgets('고정 큐레이션 링크는 이 자리에 안 온다', (tester) async {
      // 혜택이 있는 지역이어도 그렇다 — 그 둘은 혜택이 아니다
      await pumpRegion(tester, benefit: const {'text': '숙박 할인', 'policyId': 3});

      expect(find.text('대한민국 구석구석'), findsNothing);
      expect(find.text('국가유산포털'), findsNothing);
    });
  });
}
