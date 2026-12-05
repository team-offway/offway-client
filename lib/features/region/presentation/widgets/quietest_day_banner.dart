import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/theme/tokens/tokens.dart';
import '../../../../core/widgets/app_bottom_sheet.dart';
import '../../../../core/widgets/app_icon_button.dart';
import '../../domain/region_visit_metrics.dart';

/// `화요일에 가장 한산해요` — 언제 가면 덜 붐비는지 (core #438 · 시안 18860:76644).
///
/// **여러 화면이 같은 컴포넌트로 그린다.** 시안이 "이 모달은 여러 화면에서
/// 동일하게 재사용됨"이라고 못박았고, 서버도 응답 조각을 하나로 두었다 —
/// 지역 상세·코스 확정·내 코스 상세가 이 위젯 하나를 쓴다.
///
/// 값이 없으면 **그 줄을 지운다.** 서버는 재료가 모자라면 지어내지 않고
/// 비운다(요일당 40일 미만·격차 10% 미만). 없는 숫자를 채워 보였다가 틀리면
/// 우리가 내리는 모든 숫자를 안 믿게 된다.
class QuietestDayBanner extends StatelessWidget {
  const QuietestDayBanner({super.key, required this.quietestDay});

  final QuietestDay? quietestDay;

  @override
  Widget build(BuildContext context) {
    final day = quietestDay;
    if (day == null) return const SizedBox.shrink();

    return Container(
      width: double.infinity,
      // 시안 실측 — 좌우 15, 위아래 15 (프레임 54 안에 24짜리 줄)
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 15),
      decoration: BoxDecoration(
        color: AppColors.backgroundElevatedAlternative,
        borderRadius: BorderRadius.circular(14),
      ),
      // 줄 높이를 24로 못박는다 — i 버튼은 손가락 몫으로 44×44를 차지하는데,
      // 그대로 두면 카드가 시안(54)보다 20 높아진다. 탭 영역은 그대로 두고
      // 넘치는 만큼만 위아래로 흘려보낸다
      child: SizedBox(
        height: 24,
        child: Row(
          children: [
            // 시안이 쓰는 bulk 변형 — 기존 ic_clock은 회색 외곽선이라 다르다.
            // 에셋에 색이 박혀 있어 덮지 않는다
            SvgPicture.asset(
              'assets/icons/ic_clock_bulk.svg',
              width: 24,
              height: 24,
            ),
            const SizedBox(width: 6),
            Expanded(child: _headline(day)),
            // 이 숫자가 어디서 왔는지 묻는 자리 — 출처까지 여기서 밝힌다.
            // OverflowBox로 44 탭 영역을 24 줄 안에서 유지한다
            SizedBox(
              width: 24,
              child: OverflowBox(
                maxHeight: 44,
                maxWidth: 44,
                child: AppIconButton(
                  icon: Icons.info_outline,
                  // 시안은 속이 빈 원형 i — ic_circle_info는 속이 찬 변형이다
                  // (랜덤 지역 화면과 같은 에셋)
                  asset: 'assets/icons/ic_circle_info_outline.svg',
                  size: 24,
                  // 시안은 Label/Assistive(28%)다. 에셋 자체는 불투명하니
                  // 토큰 알파가 그대로 농도가 된다
                  tintAsset: true,
                  color: AppColors.labelAssistive,
                  onTap: () => showQuietestDaySheet(context, day),
                  semanticLabel: '한산한 요일 안내',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 요일만 브랜드색 — 시안이 '화요일'에만 색을 준다
  Widget _headline(QuietestDay day) {
    return Text.rich(
      TextSpan(
        style: AppTypography.body2NormalMedium.copyWith(
          color: AppColors.labelNormal,
        ),
        children: [
          TextSpan(
            text: day.label,
            style: const TextStyle(color: AppColors.primaryStrong),
          ),
          const TextSpan(text: '에 가장 한산해요'),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// i를 누르면 올라오는 안내 — 숫자의 근거와 출처를 밝힌다.
///
/// **출처를 함께 적는다.** 관광빅데이터에서 온 값이고, 근거 없이 숫자만
/// 보이면 어디까지 믿을지 판단할 수 없다.
Future<void> showQuietestDaySheet(BuildContext context, QuietestDay day) {
  return showAppBottomSheet<void>(
    context,
    builder: (sheetContext) => Stack(
      children: [
        Padding(
          // 시안(1583:38596) — 좌우 23, 위아래 28. 오른쪽은 닫기(22)와
          // 그 사이 12 까지 비워 제목이 길어져도 닫기를 덮지 않는다
          padding: const EdgeInsets.fromLTRB(23, 28, 23 + 22 + 12, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  SvgPicture.asset(
                    'assets/icons/ic_clock_bulk.svg',
                    width: 24,
                    height: 24,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text.rich(
                      TextSpan(
                        style: AppTypography.headline2Bold.copyWith(
                          color: AppColors.labelNormal,
                        ),
                        children: [
                          TextSpan(
                            text: day.label,
                            style: const TextStyle(
                              color: AppColors.primaryStrong,
                            ),
                          ),
                          const TextSpan(text: '에 가장 한산해요'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              // 시안 실측: 제목 아래 12
              const SizedBox(height: 12),
              Text(
                '최근 1년간 방문객 데이터를 보면,\n'
                '${day.label} 방문객이 다른 요일보다 '
                '약 ${day.percentLessThanOtherDays}% 적어요.',
                style: AppTypography.label1NormalMedium.copyWith(
                  color: AppColors.labelAlternative,
                ),
              ),
              // 시안 실측: 본문 아래 24
              const SizedBox(height: 24),
              Text(
                '출처 · 관광빅데이터',
                style: AppTypography.caption1Medium.copyWith(
                  color: AppColors.labelAssistive,
                ),
              ),
            ],
          ),
        ),
        // 시안은 닫기(22×22)를 제목 줄이 아니라 **시트 오른쪽 위**에 둔다 —
        // 글리프가 오른쪽 26 · 위 28 이라 제목 행과 윗변이 맞는다.
        //
        // **글리프 기준으로 맞춘다.** AppIconButton 은 글리프를 44 탭 박스
        // 가운데에 두므로, Row 에 start 로 붙이면 박스 윗변은 맞아도
        // 글리프는 11 아래·안쪽으로 밀렸다 — 그게 QA 가 짚은 "수상한" 자리다.
        // 박스를 그만큼 당겨 글리프를 시안 좌표에 놓는다. 탭 영역은 그대로다
        Positioned(
          top: 28 - (AppIconButton.tapTarget - _closeSize) / 2,
          right: 26 - (AppIconButton.tapTarget - _closeSize) / 2,
          child: AppIconButton.close(
            size: _closeSize,
            onTap: () => Navigator.of(sheetContext).pop(),
          ),
        ),
      ],
    ),
  );
}

/// 시안의 닫기 글리프 — 이 시트만 24 가 아니라 22 다
const _closeSize = 22.0;
