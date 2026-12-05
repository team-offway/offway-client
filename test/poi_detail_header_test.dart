import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offway/features/course/presentation/poi_detail_screen.dart';
import 'package:offway/features/policy/presentation/benefit_badge.dart';
import 'package:offway/features/course/application/course_providers.dart';

/// 장소 상세 상단바 — 들어온 경로에 따라 지역명을 띄운다.
void main() {
  const poi = {
    'title': '금수사',
    'catchphrase': '예술을 캐는 광산',
    'overview': '청춘! 이는 듣기만 하여도 가슴이 설레는 말이다.',
    'address': '강원특별자치도 정선군 고한읍 함백산로 1445-44',
    'lat': 37.1,
    'lng': 128.8,
  };

  Widget wrap({String? regionName, Map<String, dynamic>? extra}) =>
      ProviderScope(
        overrides: [
          poiDetailProvider(
            'X',
          ).overrideWith((ref) async => {...poi, ...?extra}),
        ],
        child: MaterialApp(
          home: PoiDetailScreen(
            contentId: 'X',
            name: '금수사',
            regionName: regionName,
          ),
        ),
      );

  testWidgets('지역 상세에서 들어오면 상단바에 지역명이 뜬다', (tester) async {
    await tester.pumpWidget(wrap(regionName: '동구 · 부산광역시'));
    await tester.pump();

    expect(find.text('동구 · 부산광역시'), findsOneWidget);
    // 장소명은 본문에서만 크게 보여준다 — 상단바에 넣으면 두 번 보인다
    expect(find.text('금수사'), findsOneWidget);
  });

  testWidgets('코스에서 들어오면 상단바를 비운다', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();

    // 어느 지역인지 이미 알고 들어온 경로라 지역명을 띄우지 않는다
    expect(find.text('동구 · 부산광역시'), findsNothing);
    expect(find.text('금수사'), findsOneWidget);
  });

  testWidgets('운영시간·휴무일을 타입별 블록에서 읽어 기본정보에 그린다', (tester) async {
    // 서버는 최상위를 비우고 culture·food·stay 블록에 담아 준다 —
    // 최상위만 읽던 때는 늘 '정보없음'이었다
    await tester.pumpWidget(
      wrap(
        extra: const {
          'culture': {'useTime': '화요일~금요일 09:00~22:00', 'restDate': '매주 월요일'},
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('화요일~금요일 09:00~22:00'), findsOneWidget);
    expect(find.text('매주 월요일'), findsOneWidget);
  });

  testWidgets('지도 버튼은 길찾기가 아니라 장소를 연다고 말한다', (tester) async {
    // 길찾기로 열면 지도 앱이 경로부터 잡아, 어디인지 보려던 사용자가
    // 한 번 더 빠져나와야 했다
    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();

    expect(find.text('지도에서 보기'), findsOneWidget);
    expect(find.text('길 찾기'), findsNothing);
  });

  testWidgets('혜택이 객체로 와도 뱃지를 그린다 (core #418)', (tester) async {
    // 서버가 문자열에서 객체로 바꾼 자리다 — `as String?`으로 읽던 때는
    // 혜택이 붙은 장소에서만 상세가 통째로 터졌다
    await tester.pumpWidget(
      wrap(
        extra: {
          'benefit': {
            'text': '숙박 할인',
            'policyType': 'STAY_FESTA',
            'policyId': 2,
            'applyUrl': 'https://ktostay.visitkorea.or.kr',
          },
        },
      ),
    );
    await tester.pump();

    expect(find.text('숙박 할인'), findsOneWidget);
    expect(find.byType(BenefitBadge), findsOneWidget);
  });

  testWidgets('혜택이 없으면 뱃지 자리도 없다', (tester) async {
    await tester.pumpWidget(wrap());
    await tester.pump();

    expect(find.byType(BenefitBadge), findsNothing);
  });
}
