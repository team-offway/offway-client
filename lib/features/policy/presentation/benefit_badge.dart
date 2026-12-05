import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/theme/tokens/tokens.dart';
import '../domain/region_benefit.dart';
import 'policy_detail_sheet.dart';

/// 혜택 뱃지 — 누르면 정책 상세 시트가 올라온다.
///
/// 지역 카드·지역 상세·후보 지역·장소 상세가 **같은 값을 같은 모양으로**
/// 그린다(core #418). 예전에는 화면마다 같은 `Container`를 따로 조립해,
/// 후보 지역만 누를 수 있고 나머지는 정적인 상태가 굳어 있었다.
///
/// 색·모서리·탭 동작은 어디서나 같고 **크기만 시안대로 갈린다**([BenefitBadgeSize]).
class BenefitBadge extends StatelessWidget {
  const BenefitBadge({
    super.key,
    required this.benefit,
    this.size = BenefitBadgeSize.normal,
    this.extraCount = 0,
    this.onTap,
    this.leadingIcon = false,
  });

  final RegionBenefit benefit;

  /// 놓이는 자리에 맞는 크기. 시안이 카드와 상세에서 다르게 잡았다
  final BenefitBadgeSize size;

  /// 칩 앞에 태그 아이콘(16)을 붙인다 — 혜택 칩임을 한눈에 알리는 자리.
  /// 개수 칩(`+2`)에는 안 붙는다(시안)
  final bool leadingIcon;

  /// 이 지역에 혜택이 더 있으면 그 수 — 문구 뒤에 `+1`로 붙는다.
  /// 0이면 지금까지처럼 문구만이다
  final int extraCount;

  /// 눌렀을 때. 비우면 이 혜택의 정책 상세를 연다. 혜택이 여럿인 카드는
  /// 고르는 시트를 여는 쪽으로 바꿔 끼운다
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final policyId = benefit.policyId;
    return GestureDetector(
      // 카드 전체 탭(코스·지역)보다 안쪽이라 여기서 제스처를 먼저 받는다.
      // policyId가 없으면 열 상세가 없어 탭을 막는다 — 눌러도 아무 일도
      // 안 일어나는 자리를 남기지 않는다
      onTap:
          onTap ??
          (policyId == null
              ? null
              : () => showPolicyDetailSheet(context, policyId)),
      behavior: HitTestBehavior.opaque,
      child: extraCount > 0
          // 혜택이 더 있으면 `+1`을 **따로 작은 칩**으로 옆에 둔다. 문구 안에
          // 붙이면 서버가 준 혜택 문구가 바뀐 것처럼 읽힌다.
          //
          // 시안(홈 카드 Badge 2): 회색(Fill/Normal) 바탕에 Label/Alternative
          // 글자, 뱃지 사이 6 — 혜택 문구가 브랜드색이고 개수는 한 단계 낮다
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Chip(text: benefit.text, size: size, icon: leadingIcon),
                const SizedBox(width: 6),
                _Chip(text: '+$extraCount', size: size, neutral: true),
              ],
            )
          : _Chip(text: benefit.text, size: size, icon: leadingIcon),
    );
  }
}

/// 뱃지 한 알 — 브랜드색 8% 배경에 브랜드색 글자(시안 Badge).
/// 회색(Fill/Normal)은 분류용 뱃지 색이라 혜택 문구에는 안 쓴다.
///
/// [neutral]은 개수 칩(`+2`) 자리다 — 시안 Badge 2가 회색 바탕에
/// Label/Alternative 글자라, 혜택 문구보다 한 단계 낮게 읽힌다
class _Chip extends StatelessWidget {
  const _Chip({
    required this.text,
    required this.size,
    this.neutral = false,
    this.icon = false,
  });

  final String text;
  final BenefitBadgeSize size;
  final bool neutral;
  final bool icon;

  /// 시안 실측 — 아이콘 16, 글자와 4 띄운다
  static const _iconSize = 16.0;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      style: size.textStyle.copyWith(
        color: neutral ? AppColors.labelAlternative : AppColors.primaryNormal,
      ),
    );
    return Container(
      padding: size.padding,
      decoration: BoxDecoration(
        color: neutral
            ? AppColors.fillNormal
            : AppColors.primaryNormal.withValues(alpha: AppOpacity.o8),
        borderRadius: BorderRadius.circular(size.radius),
      ),
      child: icon
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 에셋이 브랜드색을 품고 있어 색을 덧입히지 않는다
                SvgPicture.asset(
                  'assets/icons/ic_tag.svg',
                  width: _iconSize,
                  height: _iconSize,
                  excludeFromSemantics: true,
                ),
                const SizedBox(width: 4),
                label,
              ],
            )
          : label,
    );
  }
}

/// 뱃지가 놓이는 자리별 크기 — 시안 실측값이다.
enum BenefitBadgeSize {
  /// 홈·지역 목록의 좁은 카드 안
  card,

  /// 후보 지역 카드 — 카드보다 넓지만 상세보다는 좁다
  candidate,

  /// 장소 상세의 본문
  normal,

  /// 지역 상세 — 지역명 바로 아래라 본문 중 가장 크다
  regionDetail;

  EdgeInsets get padding => switch (this) {
    card => const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    normal => const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    // 후보 지역 칩은 태그 아이콘이 붙으면서 지역 상세와 같은 크기가 됐다
    // (시안 1482:53577) — 높이 28, 반경 8
    candidate ||
    regionDetail => const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
  };

  TextStyle get textStyle => switch (this) {
    card => AppTypography.caption2Medium,
    normal => AppTypography.caption1Medium,
    // 가이드는 Label 2/Medium(13·w500)이다 — w600은 더 두껍다
    candidate || regionDetail => AppTypography.label2Medium,
  };

  double get radius => this == regionDetail || this == candidate ? 8 : 6;
}
