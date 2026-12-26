#!/usr/bin/env bash
# Chụp ảnh trong game ở 1920x1080, cần GPU, xvfb và game/models/. Dùng: tools/shoot.sh [chế độ] [thư mục ảnh]
#   không ghi gì: các góc mẫu ở điểm đầu và ba gương, in thêm FPS; mặc định lưu .scratch/shots
# Các chế độ sau mặc định lưu .scratch/<chế độ> (close: .scratch/closeups):
#   close       : cận cảnh từng phần của xe
#   drive       : tài xế máy lái hết tuyến, chụp ở vài mốc
#   gauges      : góc ghế lái lúc 0, 60, 100 km/h, lùi, đánh lái, kèm số của lõi
#   lights      : từng loại đèn lúc trời tối và ban ngày, đèn báo, gạt mưa
#   seat        : ba tư thế ghế, ba gương trước và sau khi chỉnh, màn hình chỉnh
#   shifter     : cần số ở từng số của số sàn và số tự động
#   camera      : góc ngoài xe, lúc đổi góc, nhìn quanh, bảng phím
#   chase       : camera sau xe cạnh cột, dưới giá long môn, sát hộ lan, lúc đổi góc
#   body        : thân xe chúi, ngóc, nghiêng theo hệ treo
#   manual      : đồng hồ và câu nhắc của xe số sàn
#   roads       : mạng đường thử nhìn từ trên và từ ghế lái ở từng nút giao
#   signs       : bảng tổng hợp biển báo, biển nhìn từ ghế lái ở 30 m và 80 m, đèn tín hiệu ba màu, giá long môn, ban đêm, vài biển của tuyến đang chơi.
#                 SIGNS_VIEWS=ten1,ten2 để chỉ chụp vài ảnh
#   gps         : màn hình GPS từ ghế lái và cận cảnh: đi thẳng, trước chỗ rẽ, đang tìm đường, tới đích...; HUD khi nhìn từ sau xe
#   town        : ngã tư đô thị mẫu và một đoạn phố cong, kèm số lệnh vẽ. TOWN_VIEWS=ten1,ten2 để chỉ chụp vài góc
#   route       : tuyến đang chơi: sơ đồ, rồi từng chỗ một ảnh từ ghế lái và một ảnh từ trên cao. ROUTE_VIEWS=ten1,ten2 để chỉ chụp vài ảnh,
#                 ROUTE_CAMERA="s,x,y>s,x,y;..." chụp thêm từ chỗ tùy ý (ảnh tu_do_0, tu_do_1...)
#   lessons     : sân tập từ trên cao, nhìn chéo, từ đỉnh dốc; mỗi bài đang tập từ ghế lái và từ sau xe; lượt quệt đổ cọc
#   people      : người đi bộ và xe máy có người lái trên phố mẫu, bản gần cạnh bản xa. PEOPLE_VIEWS=ten1,ten2 để chỉ chụp vài ảnh
#   quality     : cùng một góc ở ba mức đồ họa, ngã tư phố và cao tốc, từ ghế lái (kèm ba gương) và từ sau xe; ghep_* đặt ba mức cạnh nhau
#   density     : cùng một góc ghế lái ở bốn mức mật độ giao thông (Thưa, Bình thường, Đông, Ùn tắc), ngã tư phố và cao tốc; ghep_* đặt bốn mức cạnh nhau
#   traffic     : xe do máy lái: chờ đèn đỏ sau hai xe (kèm ba gương), xe ngược chiều, xe đổi làn và nhập làn trên cao tốc, ngã tư từ trên cao,
#                 cận cảnh ba xe. TRAFFIC_VIEWS=ten1,ten2 (cho_den_do, nguoc_chieu, doi_lan, nhap_lan, nga_tu_tren_cao, can_canh);
#                 đèn của các xe đó: den_phanh (đang phanh, đứng chờ, đã đi), xi_nhan (sáng, tắt), dem_pho, dem_cao_toc, dem_guong, den_can_canh (từng loại xe);
#                 xe máy: xe_may_den_do (ghế lái và ba gương), xe_may_guong_trai, xe_may_sat_le, xe_may_tren_cao, xe_may_cho_hai (đang chạy, đang đứng)
#   scenario    : tình huống bất ngờ, mỗi cách diễn: ghế lái lúc dấu hiệu đầu tiên, lúc nguy hiểm nhất, sau đó; từ trên cao và cận cảnh vai lúc nguy hiểm nhất.
#                 SCENARIO_VIEWS=ten1,ten2 (phanh_gap, cat_dau_xi_nhan, cat_dau_khong_xi_nhan, cat_dau_xe_may, nguoi_bang_ngang, xe_hong)
#   hud         : HUD lúc lái từ ghế lái và từ sau xe, ở 1920x1080, 1280x720, 960x540: thẻ phím đang hiện, đã mờ (ngày), hai cảnh báo (đêm); thẻ của
#                 số sàn và tay cầm; HUD tắt mà câu báo còn; bảng phím
# Thiếu ảnh nào trong danh sách của chế độ, quá giờ, game thoát lỗi hay có dòng ERROR trong log thì thoát khác 0 và in rõ lý do.
# Thêm hay đổi tên ảnh trong game/dev/*_shots.gd thì sửa danh sách ở đây; ảnh lạ cũng bị báo lỗi. Quá giờ đổi bằng SHOOT_SECONDS.
source "$(dirname "$0")/../scripts/lib.sh"

mirrors=(GlassL GlassC GlassR)
with_mirrors() { local n m; for n in "$@"; do for m in "${mirrors[@]}"; do echo "${n}_$m"; done; done; }

mode=views fixed=() def=shots
case ${1:-} in
  close | drive | gauges | lights | seat | shifter | camera | chase | body | manual | roads | signs | town | gps | route | quality | density | people | traffic | scenario | lessons | hud) mode=$1 def=$1 fixed=(--fixed-fps 60); shift ;;
  '' | */* | .*) ;;
  *) die "Không hiểu chế độ '$1'. Thư mục ảnh thì ghi có dấu /, ví dụ ./$1" ;;
esac
case $mode in
  views) want=(cabin cabin2 guong_phai ngoai sau "${mirrors[@]}") ;;
  close)
    def=closeups fixed=()
    want=(dau_thang dau_goc den_truoc duoi_thang duoi_goc den_sau cua_ngoai tam_cua dau_xe luoi_tan_nhiet duoi_xe nap_cop vo_lang
      tap_lo tru_a mam_banh guong guong_trong guong_trai nut_kinh ghe "${mirrors[@]}") ;;
  drive)
    fixed=(--fixed-fps 15)
    want=(1_diem_dau 2_gia_long_mon 3_cong_phai 4_dinh_doc 5_cong_trai 6_bao_diem_cuoi 7_diem_cuoi 8_da_den)
    mapfile -t -O ${#want[@]} want < <(with_mirrors "${want[@]}") ;;
  gauges) fixed=(--fixed-fps 30) want=(0_kmh 60_kmh 100_kmh lui_r lai_phai) ;;
  lights)
    want=(dem_tat_den dem_cot_{cabin,ngoai,dau_xe} dem_pha_{cabin,ngoai} dem_den_hau dem_phanh dem_lui dem_xi_nhan_trai_{truoc,sau}
      dem_khan_cap_dong_ho ngay_dau_xe_tat ngay_dau_xe_pha_xi_nhan ngay_guong_xi_nhan ngay_den_sau ngay_dong_ho ngay_cabin
      ngay_gat_mua_{nghi,1,2,cabin,cabin_het_tam} dem_gat_mua_cabin)
    mapfile -t -O ${#want[@]} want < <(with_mirrors dem_phanh dem_lui) ;;
  seat) want=(ghe_mac_dinh ghe_cao_gan ghe_thap_ngua man_hinh_ghe Glass{L,C,R}_{truoc,sau}) ;;
  shifter) want=(so_san_{R,N,1,2,3,4,5,6} tu_dong_{P,R,N,D,S,M} ghep_{so_san,tu_dong} cabin_{so_san,tu_dong}) ;;
  camera)
    want=({trong_xe,ngoai}_nhin_{trai,phai,sau} chuyen_goc_{1,2,3,4,5} ngoai_chay_thang sat_ho_lan_{doc,cheo,vuong_goc} cau_nhac
      huong_dan_phim)
    mapfile -t -O ${#want[@]} want < <(with_mirrors ngoai) ;;
  chase)
    want=(hud_{0,100}_kmh canh_cot_den{,_nhin_phai} sat_ho_lan{,_cheo} duoi_gia_long_mon ben_canh_bien
      chuyen_{vao_trong,ra_ngoai}_{toi_dan,doi_cho,sang_lai}) ;;
  body) want=(dung_yen{,_sau} tang_toc phanh_gap{,_ghe_lai} cua_phai{,_ghe_lai}) ;;
  manual) want=(so_san_{may_tat,so_3,chet_may} tu_dong_so_s) ;;
  roads)
    want=(tren_{toan_mang,nga_tu,nga_tu_gan,nga_ba,nhap,nhap_mui,het_lan,tach,bai_do,bao_loi} tren_{nga_tu,nga_ba,nhap,tach,bai_do}_chu_thich
      lai_{toi_nga_tu,trong_nga_tu_re_phai,toi_nga_ba,duong_dan,sap_nhap,dang_nhap,sap_het_lan,toi_loi_ra,o_mui_tach,trong_loi_ra}
      lai_{nga_tu_re_trai,nga_ba_tu_bac,pho_vong_cong}) ;;
  route)
    want=(so_do_tuyen {ghe,tren}_{bai_dau,pho_dau,nga_tu_1,pho_cong,nga_ba,dai_lo,nga_tu_2,nga_tu_3,het_pho,ngoai_thanh,ngoai_thanh_xa}
      {ghe,tren}_{len_duong_dan,sap_nhap,nhap,cao_toc,cau_vuot,loi_ra,trong_loi_ra,nga_ba_cuoi,dich})
    [[ -z ${ROUTE_VIEWS:-} ]] || IFS=, read -ra want <<<"$ROUTE_VIEWS"
    if [[ -n ${ROUTE_CAMERA:-} ]]; then
      IFS=';' read -ra free <<<"$ROUTE_CAMERA"
      for i in "${!free[@]}"; do want+=("tu_do_$i"); done
    fi ;;
  quality)
    want=({nga_tu,cao_toc}_{ghe,sau}_{thap,vua,cao} ghep_{nga_tu,cao_toc}_{ghe,sau})
    mapfile -t -O ${#want[@]} want < <(with_mirrors {nga_tu,cao_toc}_ghe_{thap,vua,cao}) ;;
  density) want=({nga_tu,cao_toc}_{thua,binh_thuong,dong,un_tac} ghep_{nga_tu,cao_toc}) ;;
  traffic)
    want=()
    for v in $(tr , ' ' <<<"${TRAFFIC_VIEWS:-cho_den_do,nguoc_chieu,doi_lan,nhap_lan,nga_tu_tren_cao,can_canh,den_phanh,xi_nhan,dem_pho,dem_cao_toc,dem_guong,den_can_canh,xe_may_den_do,xe_may_guong_trai,xe_may_sat_le,xe_may_tren_cao,xe_may_cho_hai,nguoi_qua_duong,nguoi_via_he,nguoi_cho_goc_pho,nguoi_nga_tu_tren_cao,nguoi_can_canh}"); do
      case $v in
        cho_den_do) want+=(cho_den_do cho_den_do_Glass{L,C,R}) ;;
        den_phanh) want+=(den_phanh_{dang_phanh,da_di} den_phanh_dung_cho{,_GlassL,_GlassC,_GlassR}) ;;
        xi_nhan) want+=(xi_nhan_{sang,tat}) ;;
        dem_guong) want+=(dem_guong{,_GlassL,_GlassC,_GlassR}) ;;
        den_can_canh) want+=(den_{dau,duoi}_{sedan,hatchback,suv,minivan,pickup,postvan,citybus,xe_so,xe_ga}) ;;
        nguoi_via_he) want+=(nguoi_via_he{,_ngang_tam_nguoi}) ;;
        nguoi_cho_goc_pho) want+=(nguoi_cho_goc_pho{,_can_canh}) ;;
        nguoi_can_canh) want+=(nguoi_can_canh_{1,2}) ;;
        xe_may_den_do|xe_may_guong_trai|nguoi_qua_duong) want+=("$v"{,_GlassL,_GlassC,_GlassR}) ;;
        xe_may_cho_hai) want+=(xe_may_cho_hai_{chay,dung}) ;;
        can_canh) want+=(can_canh_{sedan,citybus,pickup}) ;;
        *) want+=("$v") ;;
      esac
    done ;;
  scenario)
    want=()
    for v in $(tr , ' ' <<<"${SCENARIO_VIEWS:-phanh_gap,cat_dau_xi_nhan,cat_dau_khong_xi_nhan,cat_dau_xe_may,nguoi_bang_ngang,xe_hong}"); do
      want+=("$v"_{1_dau_hieu,2_nguy_hiem,3_sau_do,tren_cao,can_canh})
    done ;;
  hud) want=({ghe,sau}_{1920,1280,960}_{ngay_the_phim,ngay_da_mo,dem_hai_canh_bao} ghe_the_{so_san,tay_cam} ghe_tat_hud_con_cau_bao huong_dan_phim) ;;
  lessons) want=(san_{tren_cao,nhin_cheo,tu_doc} nha_dieu_hanh {do_vao_chuong,do_song_song,con_so_san,de_pa_doc,quay_dau}_{ghe,sau} coc_do) ;;
  signs)
    want=(bang_{cam,hieu_lenh,nguy_hiem,chi_dan,cao_toc,phu}
      lai_{toc_do_80,toc_do_30,cua_30,hep_30,cam_re_30,chi_huong_80,chi_huong_30,cao_toc_80,cao_toc_30,long_mon_80,long_mon_30,loi_ra_30,mui_tach_30}
      lai_{nhap_lan_30,loi_ra_gan_60,bai_do_20,gieng_da_can_canh,nhap_lan_can_canh,bai_do_can_canh}
      lai_{vao,het}_dan_cu_{40,can_canh} lai_{toi_thieu,loi_ra_day}_can_canh ba_muc_{vao_dan_cu_xa_40,toi_thieu_60,loi_ra_day_80}
      dem_vao_dan_cu_xa_40 dem_pha_{het_dan_cu_40,toi_thieu_60,loi_ra_day_80}
      den_{xanh,vang,do,do_50m,mui_ten,nga_ba} dem_{toc_do_30,toc_do_80,chi_huong_30,long_mon_80,pha_long_mon_80,den_do})
    [[ -z ${SIGNS_VIEWS:-} ]] || IFS=, read -ra want <<<"$SIGNS_VIEWS" ;;
  people)
    want=(day_nguoi gan_xa_{nguoi,xe} nguoi_{nu_tre,ong}_toan_than {nguoi_{nam_tre,nu_tre,ong,ba,hoc_sinh,co},lai_{nam,nu}}_mat buoc_{1,2,3,4} xe_{ngang,cho_hai,can_canh,mau,den_sang} ghe_lai_{5,30}_m)
    [[ -z ${PEOPLE_VIEWS:-} ]] || IFS=, read -ra want <<<"$PEOPLE_VIEWS" ;;
  gps)
    want=({di_thang,truoc_cho_re,truoc_loi_ra,dang_tim,duong_moi,da_den}{,_can_canh} {khong_duong,ngoai_duong,ca_tuyen,huong_bac,chi_ban_do}_can_canh
      hud_{truoc_cho_re,dang_tim,da_den}) ;;
  town)
    fixed=()
    want=(1_ghe_lai 1b_ghe_lai_vach_dung 2_doc_pho 3_ghe_lai_trai 4_ghe_lai_phai 5_ngang_tam_nguoi 6_day_nha 7_cot_dien 8_via_he_xe_may
      9_tu_tren_cao 10_cua_hang 11_pho_ngang 12_duong_cong 13_duong_cong_tren_cao)
    [[ -z ${TOWN_VIEWS:-} ]] || IFS=, read -ra want <<<"$TOWN_VIEWS" ;;
esac

require_models
out=$(realpath -m "${1:-$ROOT/.scratch/$def}")
mkdir -p "$out"
godot_import
# user:// riêng: ảnh không phụ thuộc cài đặt, tư thế ghế, phím đã gán của người đang dùng máy.
user=$(mktemp -d)
new=$(mktemp -d "$out/.moi-XXXXXX")
trap 'rm -rf "$user" "$new"' EXIT
log=$LOG_DIR/shoot-$mode.log
limit=${SHOOT_SECONDS:-600}
args=(--shot "$new")
[[ $mode == views ]] || args+=("$mode")
[[ $mode != people ]] || args=(--people "$new")
rc=0
XDG_DATA_HOME=$user timeout "$limit" xvfb-run -a -s '-screen 0 1920x1080x24' "$GODOT" --audio-driver Dummy --path "$ROOT/game" --resolution 1920x1080 "${fixed[@]}" \
  -- "${args[@]}" >"$log" 2>&1 || rc=$?
grep -E '@@|SCRIPT|ERROR|WARNING|gd:' "$log" || true
take_shots "$rc" "$limit" "$log" "$new" "$out" "${want[@]}"
