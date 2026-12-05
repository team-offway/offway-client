import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/theme/tokens/tokens.dart';
import '../../../../core/utils/korean_josa.dart';
import '../../domain/transit_access.dart';
import 'dotted_line.dart';

/// **무엇을 타고 어디에 내리는지** 알려 주는 카드 (core #97).
///
/// 코스는 "내린 곳"에서 시작한다(core #127). 그런데 화면은 그 지점을 말한
/// 적이 없어, 대중교통으로 가는 사람은 첫 장소가 왜 거기인지 알 수 없었다.
///
/// 다른 수단으로도 갈 수 있으면 아래 버튼으로 **갈아탄다.** 예전에는
/// 대안을 칩으로 늘어놓았는데, 시안이 한 번에 하나씩 보여 주는 쪽으로
/// 정리했다 — 나란히 두면 무엇이 지금 기준인지 흐려진다.
///
/// **버튼은 화면 안에서 갈아끼우지 않는다** (core #456·#458). 예전엔 대안의
/// 값만 이 자리에서 바꿔 보여 줬는데, 코스의 도착·출발 칸은 옛 지점
/// 그대로라 한 화면에서 두 값이 어긋났다 — 양양은 역과 터미널이 42km
/// 떨어져 있다. 지금은 [onModeSelected]로 서버에 보내고, 서버가 카드와
/// 도착·출발 칸을 함께 바꾼 코스를 돌려주면 그 값으로 다시 그린다.
class TransitAccessCard extends StatefulWidget {
  const TransitAccessCard({
    super.key,
    required this.access,
    this.onModeSelected,
  });

  final TransitAccess access;

  /// 버튼을 눌러 고른 수단을 서버에 보내고, 새 코스를 받아 올 때까지 기다린다.
  ///
  /// 돌아올 때까지 버튼을 잠근다 — 그 사이 다시 누르면 같은 요청이 두 번 간다.
  /// null이면 버튼을 그리지 않는다 (공유 링크처럼 바꿀 권한이 없는 자리).
  final Future<void> Function(TransitOption option)? onModeSelected;

  @override
  State<TransitAccessCard> createState() => _TransitAccessCardState();
}

class _TransitAccessCardState extends State<TransitAccessCard> {
  /// 서버에 보내고 답을 기다리는 중인가 — 그동안 버튼은 눌러도 아무 일이 없다
  bool _busy = false;

  TransitAccess get _shown => widget.access;

  /// 버튼이 보낼 수단 — 갈아탈 수 있는 첫 대안.
  ///
  /// 수단 코드(`mode`)가 없는 대안은 서버에 보낼 수 없고, **노선이 없는
  /// 대안**(core #513)은 보내면 없는 길로 코스를 다시 짜게 되니 둘 다
  /// 건너뛴다. 보낼 곳([TransitAccessCard.onModeSelected])이 없으면 버튼
  /// 자체를 두지 않는다 — 눌러도 아무 일이 없는 버튼은 고장으로 읽힌다.
  TransitOption? get _next {
    if (widget.onModeSelected == null) return null;
    for (final option in widget.access.alternatives) {
      if (option.isSelectable) return option;
    }
    return null;
  }

  Future<void> _swap(TransitOption option) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onModeSelected!(option);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 내리는 곳조차 모르면 할 말이 없다 — 자리를 비운다
    if (!_shown.isPresentable) return const SizedBox.shrink();

    final next = _next;

    return Container(
      width: double.infinity,
      // 시안 실측 — 좌우 20.5, 위 14.5, 아래는 버튼 유무로 갈린다
      padding: EdgeInsets.fromLTRB(
        20.5,
        14.5,
        20.5,
        next == null ? 18.5 : 14.5,
      ),
      decoration: BoxDecoration(
        color: AppColors.backgroundNormalAlternative,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 시안이 이 자리를 브랜드색에서 회색으로 낮췄다 — 무엇을 타는지
              // 알리는 줄이지 강조할 자리는 아니다. 에셋은 코스 저장 안내가
              // 브랜드색 48로 그대로 쓰므로 여기서만 덮는다
              SvgPicture.asset(
                'assets/icons/ic_location_tick.svg',
                width: 24,
                height: 24,
                colorFilter: const ColorFilter.mode(
                  AppColors.labelAlternative,
                  BlendMode.srcIn,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _headline,
                  style: AppTypography.body2NormalBold.copyWith(
                    color: AppColors.labelNormal,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 아이콘 한가운데(24의 절반)에서 아래로 흘리는 점선.
                // 코스 타임라인이 번호를 잇는 것과 같은 뜻이다 — 위 줄에서
                // 이어지는 말임을 선으로 붙든다.
                //
                // **문구가 없어도 그린다.** 서버가 소요시간을 아직 못 잰
                // 구간에서는 둘째 줄이 통째로 비는데, 그때 점선까지 사라지면
                // 같은 카드가 지역마다 다르게 보인다
                SizedBox(
                  width: 24,
                  child: Center(child: DottedVerticalLine.transit()),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 아는 만큼만 말한다. 아무것도 모르면 빈 문자열이라도
                      // 줘야 줄 높이가 잡혀 점선이 그려진다 — 자리는 점선이
                      // 지킨다.
                      //
                      // 예전에는 이 아래에 탈 수 있는 편들(시간표, core #420)이
                      // 붙었다. 내 코스에서 빼 달라는 요청으로 걷어냈고 서버
                      // 응답의 `departures`는 읽지 않는다
                      Text(
                        _detail ?? '',
                        style: AppTypography.label1NormalMedium.copyWith(
                          color: AppColors.labelAlternative,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_swapLabel case final String label) ...[
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.only(left: 30),
              child: _SwapButton(
                label: label,
                // 답을 기다리는 동안은 눌러도 아무 일이 없다 — 두 번 보내지 않게
                onTap: _busy ? null : () => _swap(next!),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 버튼에 쓸 말 — 보낼 수단이 없으면 null이라 버튼을 안 그린다.
  ///
  /// 갈아탄 뒤에는 서버가 새 수단을 대표로, 옛 수단을 대안으로 돌려주므로
  /// 이 줄이 자연히 '돌아가기'가 된다 — 따로 기억할 것이 없다
  String? get _swapLabel {
    final next = _next;
    return next == null ? null : '${withEuro(next.modeLabel)} 보기';
  }

  /// `기차로 정선까지` — 수단 이름은 서버가 정한 한글을 그대로 쓴다.
  ///
  /// 조사는 받침을 보고 고른다 — `여객선`처럼 받침이 있으면 '으로'다
  String get _headline => '${withEuro(_shown.modeLabel)} ${_shown.toPlace}까지';

  /// 둘째 줄 — 아는 만큼만 말한다.
  ///
  /// 버스·여객선은 시간표를 못 물어(요청 시점에 조회가 안 된다) 소요시간이
  /// 없을 수 있다. 그때는 출발지만이라도 알린다.
  ///
  /// **노선이 없으면 그렇게만 말한다** (core #513). 출발지·거리를 그대로
  /// 두면 "센트럴시티에서 출발"이 없는 길을 직통처럼 읽히게 한다 — 서버가
  /// 고친 것을 화면이 되돌리는 셈이다.
  String? get _detail {
    if (_shown.status == TransitStatus.noRoute) return noRouteMessage;
    final parts = <String>[
      if (_shown.fromPlace != null) '${_shown.fromPlace}에서 출발',
      // 허브를 한 번 거친다(core #508). 소요시간은 두 구간 합에 환승 대기를
      // 더한 값이라 뒤에 오는 '약 N시간'이 그 길 전체를 말한다
      if (_shown.viaPlace case final String via) '$via 경유',
      if (_shown.vehicleType case final String type)
        if (_shown.durationLabel case final String duration)
          '$type 약 $duration'
        else
          type
      else if (_shown.durationLabel case final String duration)
        '약 $duration',
      // 직선거리다(core #380) — 주행거리가 아니라고 서버가 못박았다.
      // 시안 문구가 '200km'라 단위만 붙인다
      if (_shown.distanceKm case final int km) '${km}km',
    ];
    if (parts.isEmpty) return null;
    return parts.join(' • ');
  }
}

/// 노선이 없는 구간의 둘째 줄 (core #513) — 날짜를 바꾸면 되는 '그날 미운행'과
/// 다르다. 다른 수단을 봐야 하는 사정이라 갈아타는 버튼이 그 답이 된다
const noRouteMessage = '이 구간은 노선이 없어요';

/// `시외버스로 보기` — 다른 수단으로 갈아끼우는 버튼.
///
/// 화살표가 서로 엇갈린 아이콘을 앞에 둔다. 바깥으로 나가는 것이 아니라
/// **이 자리에서 바뀐다**는 뜻이라, 쉐브론이나 링크 아이콘은 맞지 않는다.
class _SwapButton extends StatelessWidget {
  const _SwapButton({required this.label, required this.onTap});

  final String label;

  /// null이면 잠긴 상태 — 모양은 그대로 두고 탭만 흘려보낸다
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          // 시안 실측 — 좌우 8·상하 5, 반경 8. 채우지 않고 테두리만 둔다
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.lineNormalNeutral),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 화살표가 엇갈린 아이콘 — 바깥으로 나가는 것이 아니라
              // 이 자리에서 바뀐다는 뜻이라 쉐브론·링크는 맞지 않는다.
              // 에셋 원본색이 #37383C(Label/Alternative)라 덮지 않는다
              SvgPicture.asset(
                'assets/icons/ic_change.svg',
                width: 16,
                height: 16,
                excludeFromSemantics: true,
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: AppTypography.label2Bold.copyWith(
                  color: AppColors.labelAlternative,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
