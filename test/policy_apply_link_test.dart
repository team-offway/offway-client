import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offway/core/theme/app_theme.dart';
import 'package:offway/features/policy/data/policy_repository.dart';
import 'package:offway/features/policy/presentation/policy_detail_sheet.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'support/fake_url_launcher.dart';

/// 혜택 정책의 '신청하러 가기' — 앱 안에서 여는 것을 고정한다.
///
/// 지자체 신청 페이지를 사파리로 띄우면, 혜택을 확인하다 앱 밖으로 튕겨
/// 나가 보던 정책이 무엇이었는지부터 다시 찾아야 한다. 시트 위에서 열고
/// 닫으면 그대로 돌아오게 둔다.
void main() {
  Future<FakeUrlLauncher> openSheet(
    WidgetTester tester, {
    String? applyUrl,
  }) async {
    final launcher = FakeUrlLauncher.install();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          policyDetailProvider(7).overrideWith(
            (ref) async => {
              'policyId': 7,
              'title': '숙박 할인',
              'description': '도내 등록 숙소 1박당 2만원 할인',
              'applyUrl': ?applyUrl,
              // 숙박세일 페스타는 85곳이 온다 — 시트가 이 목록으로 가득
              // 차지 않는지 본다
              'regions': const [
                {'name': '정선군 · 강원특별자치도'},
                {'name': '영월군 · 강원특별자치도'},
              ],
            },
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showPolicyDetailSheet(context, 7),
                  child: const Text('열기'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    return launcher;
  }

  testWidgets('닫기(X)는 화면 오른쪽에서 16에 선다 — 혜택 고르는 시트와 같은 자리', (tester) async {
    await openSheet(tester);

    // 버튼(44)이 아니라 아이콘(24) 기준이다 — 시안이 재는 자리다
    final icon = tester.getRect(
      find.descendant(
        of: find.bySemanticsLabel('닫기'),
        matching: find.byType(SvgPicture),
      ),
    );
    final screen = tester.getRect(find.byType(MaterialApp));
    expect(screen.right - icon.right, closeTo(16, 0.5));
  });

  testWidgets('신청 페이지는 앱 안 브라우저로 연다', (tester) async {
    final launcher = await openSheet(
      tester,
      applyUrl: 'https://example.gov.kr/apply',
    );

    await tester.tap(find.text('신청하러 가기'));
    await tester.pumpAndSettle();

    expect(launcher.lastUrl, 'https://example.gov.kr/apply');
    // 사파리 앱으로 이탈(externalApplication)하면 보던 정책으로 돌아올 수 없다
    expect(launcher.lastMode, PreferredLaunchMode.inAppBrowserView);
    expect(launcher.launchCount, 1);
  });

  testWidgets('신청 주소가 없으면 버튼을 두지 않는다', (tester) async {
    // 눌러도 갈 곳이 없는 버튼은 고장으로 읽힌다
    await openSheet(tester);
    expect(find.text('신청하러 가기'), findsNothing);
  });

  testWidgets('https가 아닌 주소면 버튼을 두지 않는다', (tester) async {
    // 눌러도 토스트만 뜨는 버튼은 없느니만 못하다
    await openSheet(tester, applyUrl: 'http://example.gov.kr/apply');
    expect(find.text('신청하러 가기'), findsNothing);
  });

  testWidgets('플러그인이 예외를 던져도 안내한다', (tester) async {
    final launcher = await openSheet(
      tester,
      applyUrl: 'https://example.gov.kr/apply',
    );
    launcher.throws = true;

    await tester.tap(find.text('신청하러 가기'));
    await tester.pumpAndSettle();

    expect(find.text('신청 페이지를 열지 못했어요'), findsOneWidget);
  });

  testWidgets('해당 지역 목록은 시트에 두지 않는다', (tester) async {
    // 85곳이 오는 정책이 있어, 한 줄로 이으면 시트가 지역명으로만 찬다.
    // 뱃지를 누른 사람은 이미 그 지역을 보고 있어 답이 나와 있고,
    // 전체 목록이 궁금하면 신청 페이지가 정본이다
    await openSheet(tester, applyUrl: 'https://example.gov.kr/apply');

    expect(find.text('해당 지역'), findsNothing);
    expect(find.textContaining('정선군'), findsNothing);
  });

  testWidgets('못 열면 왜 안 됐는지 알린다', (tester) async {
    final launcher = await openSheet(
      tester,
      applyUrl: 'https://example.gov.kr/apply',
    );
    launcher.succeeds = false;

    await tester.tap(find.text('신청하러 가기'));
    await tester.pumpAndSettle();

    expect(find.text('신청 페이지를 열지 못했어요'), findsOneWidget);
  });
}
