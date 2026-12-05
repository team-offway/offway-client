import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:offway/core/theme/app_theme.dart';
import 'package:offway/features/course/data/course_tooltip_storage.dart';
import 'package:offway/core/widgets/app_tooltip_bubble.dart';
import 'package:offway/features/course/presentation/saved_course_screen.dart';
import 'package:offway/features/region/domain/region_visit_metrics.dart';
import 'package:offway/features/course/application/course_providers.dart';

/// 저장 코스 화면의 공유 유도 툴팁 (시안 18860:76589).
///
/// **신규 기능의 위치를 한 번 알리는 자리**다(DS Tooltip 사용 예시).
/// 코스를 읽기 시작하면 할 일을 다 한 셈이라 사라지고, 다시 뜨지 않는다.
///
/// 공유 안내는 **재진입부터** 나온다 — 담고 처음 열면 '눌러서 자세히 보기'가
/// 먼저다(시안 1505:56078). 여기서는 그 안내를 이미 본 상태로 두고 잰다.
void main() {
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    // 담고 처음 열면 '눌러서 자세히 보기'가 먼저다 — 공유 안내를 재려면
    // 그 단계를 지난 상태여야 한다
    await CourseTooltipStorage(
      const FlutterSecureStorage(),
    ).markDetailHintDone('1');
  });

  /// 오늘에서 [days]일 떨어진 날짜. **고정 날짜를 쓰면 그날이 지나는 순간
  /// 테스트가 깨진다** — 툴팁은 종료일이 오늘보다 이전인지로 갈린다
  String dateFrom(int days) {
    final d = DateUtils.dateOnly(DateTime.now()).add(Duration(days: days));
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
  }

  ({Map<String, dynamic> saved, Map<String, dynamic> course}) detail({
    bool leaveDeducted = false,
    required String travelDate,
  }) => (
    saved: {
      'id': '1',
      'regionName': '정선군',
      'travelDate': travelDate,
      'startDate': travelDate,
      'endDate': travelDate,
      'shareToken': 'abc',
      'leaveDeducted': leaveDeducted,
    },
    course: {
      'regionName': '정선군',
      'visitMetrics': RegionVisitMetrics.parse(const {
        'quietestDay': {'label': '화요일', 'percentLessThanOtherDays': 24},
      }),
      'durationDays': 1,
      'travelDate': travelDate,
      'days': [
        {
          'day': 1,
          'date': travelDate,
          'dayOfWeek': '목',
          'places': [
            for (var i = 1; i <= 8; i++)
              {
                'name': '장소 $i',
                'category': '관광',
                'kind': 'SIGHT',
                'poiContentId': '$i',
                'travelMinutes': 10,
              },
          ],
        },
      ],
    },
  );

  Future<void> pump(
    WidgetTester tester, {
    bool leaveDeducted = false,
    String? travelDate,
  }) async {
    tester.view.physicalSize = const Size(402 * 3, 874 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savedCourseDetailProvider('1').overrideWith(
            (ref) async => detail(
              leaveDeducted: leaveDeducted,
              // 기본은 내일 — 아직 안 끝난 여행이다
              travelDate: travelDate ?? dateFrom(1),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SavedCourseScreen(savedId: '1'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // 노출 이력을 Keychain 에서 읽어 온 뒤에야 어느 안내를 띄울지 정해진다
    await tester.pumpAndSettle();
  }

  testWidgets('들어오면 공유 버튼을 가리켜 알린다', (tester) async {
    await pump(tester);

    expect(find.byType(AppTooltipBubble), findsOneWidget);
    expect(find.text('코스를 공유해보세요'), findsOneWidget);
  });

  testWidgets('스크롤을 내리면 사라진다', (tester) async {
    await pump(tester);

    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();

    expect(find.byType(AppTooltipBubble), findsNothing);
  });

  testWidgets('맨 위로 돌아와도 다시 뜨지 않는다', (tester) async {
    // 한 번 알렸으면 할 일을 다 했다 — 돌아올 때마다 뜨면 잔소리가 된다
    await pump(tester);

    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(find.byType(AppTooltipBubble), findsNothing);
  });

  testWidgets('닫기를 누르면 사라진다', (tester) async {
    await pump(tester);
    expect(find.byType(AppTooltipBubble), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('안내 닫기'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(AppTooltipBubble), findsNothing);
  });

  testWidgets('이미 다녀온 여행이면 안 뜬다 — 앞으로 갈 사람에게만 쓸모가 있다', (tester) async {
    await pump(tester, travelDate: dateFrom(-2));

    expect(find.byType(AppTooltipBubble), findsNothing);
  });

  testWidgets('아직 안 끝난 여행에는 뜬다 — 목록의 지난 여행 탭과 같은 기준', (tester) async {
    // 서버는 종료일이 오늘보다 이전인 코스만 '지난 여행'으로 본다.
    // 연차를 미리 차감했어도 여행이 안 끝났으면 공유할 이유가 있다
    await pump(tester, leaveDeducted: true);

    expect(find.byType(AppTooltipBubble), findsOneWidget);
  });

  testWidgets('내 코스에서는 한산한 요일을 안 보여준다 — 담은 순간 날짜가 정해진다', (tester) async {
    await pump(tester);

    expect(find.textContaining('화요일'), findsNothing);
  });

  testWidgets('화살표를 시안 자리에 둔다', (tester) async {
    // 시안(18860:76589) 실측 — 툴팁 191 안에서 화살표는 x=163, 폭 20.
    // 오른쪽 여백 8이 코너 반지름 8과 정확히 만나 겹치지 않는다.
    // 한때 반지름을 더해 16으로 뒀다가 화살표가 8만큼 왼쪽으로 밀렸다
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: AppTooltipBubble(text: '코스를 공유해보세요'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bubble = tester.getRect(find.byType(AppTooltipBubble));
    // 화살표는 시안 20×8 — 키로 집는다
    final arrow = tester.getRect(find.byKey(AppTooltipBubble.arrowKey));

    expect(bubble.right - arrow.right, closeTo(8, 0.5));
    expect(arrow.width, 20);
  });

  testWidgets('화살표가 공유 아이콘 가운데를 가리킨다', (tester) async {
    await pump(tester);

    final share = tester.getRect(find.bySemanticsLabel('공유하기'));
    final arrow = tester.getRect(find.byKey(AppTooltipBubble.arrowKey));

    expect(arrow.center.dx, closeTo(share.center.dx, 0.5));
  });

  testWidgets('시안 크기를 지킨다', (tester) async {
    // 말풍선이 부모 폭을 다 먹으면 화살표가 붙을 자리를 잃는다
    // 테마를 줘야 Pretendard로 잰다 — 기본 서체는 폭이 달라 시안과 어긋난다
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.centerRight,
            child: AppTooltipBubble(text: '코스를 공유해보세요', onClose: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 시안 실측 162.2×44 — 글자 115 + 여백 12·12 + 간격 6 + 닫기 19.2
    final size = tester.getSize(find.byType(AppTooltipBubble));
    expect(size.width, closeTo(162, 3));
    expect(size.height, 44);
  });
}
