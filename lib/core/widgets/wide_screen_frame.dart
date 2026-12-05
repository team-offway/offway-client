import 'package:material_ui/material_ui.dart';

import '../theme/tokens/tokens.dart';

/// 본문이 넓어질 수 있는 최대 폭.
///
/// 아이폰 듀오를 펼쳐 세로로 든 폭(669)까지는 그대로 채우고, 가로로 든
/// 폭(안전 영역을 뺀 867)부터 가운데로 모은다. 화면이 전부 폰 한 열
/// 배치라, 그 이상 늘리면 버튼·입력창이 한 줄을 통째로 차지하고 지역 카드
/// 한 장이 화면을 덮는다(#433)
const double kMaxContentWidth = 680;

/// 넓은 화면에서 앱 전체를 [kMaxContentWidth] 폭으로 가운데에 세운다.
///
/// **화면마다 하지 않고 앱 루트에서 한 번에 한다.** 라우터 바깥에 두므로
/// 바텀시트·모달·토스트까지 같은 폭 안에 뜬다 — 화면만 좁히면 시트가
/// 화면 끝에서 끝까지 깔린다.
///
/// 안쪽에는 **좁힌 폭을 화면 크기로 알려 준다.** 폭을 직접 읽어 배치하는
/// 화면(`MediaQuery.sizeOf`)이 진짜 폭을 보면 좁힌 틀 밖으로 넘친다.
///
/// 좌우 안전 영역은 여기서 다 쓴다 — 듀오는 카메라·상태 표시가 **한쪽
/// 옆**에 있어 비대칭이다. 남는 폭을 그 안쪽에서 나눠 가운데를 잡고,
/// 안쪽에는 좌우 0 으로 넘긴다(두 번 비우지 않게).
///
/// 폰에서는 아무 일도 하지 않는다
class WideScreenFrame extends StatelessWidget {
  const WideScreenFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final safeWidth = media.size.width - media.padding.horizontal;
    if (safeWidth <= kMaxContentWidth) return child;

    final spare = (safeWidth - kMaxContentWidth) / 2;
    return ColoredBox(
      // 화면 바탕과 같은 색 — 띠가 아니라 여백으로 보이게. 테마의
      // scaffoldBackgroundColor 는 쓰지 않는다: 화면들이 바탕을 이 토큰으로
      // 직접 칠해, 테마 기본색(옅은 보랏빛)을 쓰면 양옆만 색이 다르다
      color: AppColors.backgroundNormal,
      child: Padding(
        padding: EdgeInsets.only(
          left: media.padding.left + spare,
          right: media.padding.right + spare,
        ),
        child: MediaQuery(
          data: media.copyWith(
            size: Size(kMaxContentWidth, media.size.height),
            padding: media.padding.copyWith(left: 0, right: 0),
            viewPadding: media.viewPadding.copyWith(left: 0, right: 0),
          ),
          child: child,
        ),
      ),
    );
  }
}
