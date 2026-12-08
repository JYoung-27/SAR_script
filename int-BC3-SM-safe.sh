#!/usr/bin/env bash

# ============================================================================
# int-BC3-SM-safe.sh
# InSAR processing for TSX-SM SLC AOI data
#
# 这是 int-BC3-SM.sh 的安全修正版：
# 1. 不允许在原始 SLC 数据目录中运行；
# 2. 在执行任何清理操作前检查全部输入文件；
# 3. 所有路径加引号，避免路径中含空格时出错；
# 4. 不删除原始数据，只在当前结果目录中建立链接和生成结果。
# ============================================================================

set -u
set -o pipefail

SCRIPT_NAME="$(basename "$0")"

usage() {
    cat <<EOF
用法：
  $SCRIPT_NAME <SLC数据目录> <主影像日期> <从影像日期> <Orbit_AD>

参数：
  SLC数据目录   包含 YYYYMMDD.slc 和 YYYYMMDD.slc.par 的目录
  主影像日期    例如 20231112
  从影像日期    例如 20231123
  Orbit_AD       0=不翻转，1=降轨右视，2=升轨右视，3=升轨左视

重要：请在单独的结果目录中运行，不能在 SLC 原始数据目录中运行。
EOF
}

if [[ $# -ne 4 ]]; then
    usage
    exit 2
fi

Data_dir="$1"
Master="$2"
Slave="$3"
Orbit_AD="$4"

if [[ ! -d "$Data_dir" ]]; then
    echo "ERROR: SLC 数据目录不存在：$Data_dir" >&2
    exit 1
fi

Data_dir="$(readlink -f -- "$Data_dir")"
Work_dir="$(pwd -P)"

if [[ "$Data_dir" == "$Work_dir" ]]; then
    echo "ERROR: 当前目录不能与 SLC 原始数据目录相同。" >&2
    echo "请先建立结果目录并在结果目录中运行本脚本。" >&2
    exit 1
fi

if [[ ! "$Orbit_AD" =~ ^[0-3]$ ]]; then
    echo "ERROR: Orbit_AD 必须是 0、1、2 或 3。" >&2
    exit 1
fi

Master_date="${Master:0:8}"
Slave_date="${Slave:0:8}"
Master_slc="${Master}.slc"
Master_par="${Master}.slc.par"
Slave_slc="${Slave}.slc"
Slave_par="${Slave}.slc.par"
Master_mli="${Master}.mli"
Master_mli_par="${Master}.mli.par"
Master_mli_bmp="${Master}.mli.bmp"
Master_mli_png="${Master}.mli.png"

for file in "$Master_slc" "$Master_par" "$Slave_slc" "$Slave_par"; do
    if [[ ! -f "$Data_dir/$file" ]]; then
        echo "ERROR: 找不到输入文件：$Data_dir/$file" >&2
        exit 1
    fi
done

case "$Orbit_AD" in
    0) Flip_flop_choice="-rotate 0" ;;
    1) Flip_flop_choice="-flop" ;;
    2) Flip_flop_choice="-flip" ;;
    3) Flip_flop_choice="-flop -flip" ;;
esac

echo "工作目录：$Work_dir"
echo "输入目录：$Data_dir"
echo "主影像：$Master"
echo "从影像：$Slave"
echo "Flip_flop_choice=$Flip_flop_choice"

# 只清理当前结果目录中的同名链接/副本；不会触及 Data_dir。
rm -f -- "$Master_par" "$Master_slc" "$Slave_par" "$Slave_slc"
cp -- "$Data_dir/$Master_par" .
ln -s -- "$Data_dir/$Master_slc" "$Master_slc"
cp -- "$Data_dir/$Slave_par" .
ln -s -- "$Data_dir/$Slave_slc" "$Slave_slc"

raspwr_par="1 0 1 1 1.0 0.35 gray.cm"
rasmph_par="1 0 1 1 1.0 0.35 rmg.cm"
rasmph_pwr_par="1 0 1 1 rmg.cm"
rasdt_pwr_flt_par="1 0 1 1 0 6.2832 1 rmg.cm"
rasdt_pwr_cc_par="1 0 1 1 - - 0 cc.cm"

multi_look "$Master_slc" "$Master_par" "$Master_mli" "$Master_mli_par" 1 1
Master_mli_width="$(awk '/range_samples:/ {print $2}' "$Master_mli_par")"

raspwr "$Master_mli" "$Master_mli_width" "$raspwr_par" "$Master_mli_bmp" 0 -
convert "$Master_mli_bmp" $Flip_flop_choice -verbose "$Master_mli_png"

Slave_re_slc="${Slave}.Rslc"
Slave_re_par="${Slave}.Rslc.par"
Slave_re_mli="${Slave}.Rmli"
Slave_re_mli_par="${Slave}.Rmli.par"
int_offset_par="${Slave_slc}.off"

SLC_coreg.py "$Slave_slc" "$Slave_par" "$Slave_re_slc" "$Slave_re_par" \
    "$Slave_re_mli" "$Slave_re_mli_par" "$Master_slc" "$Master_par" \
    - 1 1 --npoly 3 --thres 0.2 --no_cleaning

Int_MS="${Master_date}-${Slave_date}.int"
ave_MS_mli="${Master_date}-${Slave_date}.mli"
Int_MS_bmp="${Master_date}-${Slave_date}.int.bmp"
Int_MS_png="${Master_date}-${Slave_date}.int.png"
Int_MS_mph_bmp="${Master_date}-${Slave_date}.int.mph.bmp"
Int_MS_mph_png="${Master_date}-${Slave_date}.int.mph.png"
Slave_re_mli_bmp="${Slave}.Rmli.bmp"
Slave_re_mli_png="${Slave}.Rmli.png"
ave_MS_mli_bmp="${Master_date}-${Slave_date}.ave.mli.bmp"
ave_MS_mli_png="${Master_date}-${Slave_date}.ave.mli.png"

SLC_intf "$Master_slc" "$Slave_re_slc" "$Master_par" "$Slave_re_par" \
    "$int_offset_par" "$Int_MS" 1 1 0 - 0 0 1 1
multi_look "$Slave_re_slc" "$Slave_re_par" "$Slave_re_mli" "$Slave_re_mli_par" 1 1
ave2pwr "$Master_mli" "$Slave_re_mli" "$ave_MS_mli" "$Master_mli_width" 1.0

raspwr "$Slave_re_mli" "$Master_mli_width" "$raspwr_par" "$Slave_re_mli_bmp" 0 -
convert "$Slave_re_mli_bmp" $Flip_flop_choice -verbose "$Slave_re_mli_png"
raspwr "$ave_MS_mli" "$Master_mli_width" "$raspwr_par" "$ave_MS_mli_bmp" 0 -
convert "$ave_MS_mli_bmp" $Flip_flop_choice -verbose "$ave_MS_mli_png"
rasmph "$Int_MS" "$Master_mli_width" "$rasmph_par" "$Int_MS_bmp" 0
convert "$Int_MS_bmp" $Flip_flop_choice -verbose "$Int_MS_png"
rasmph_pwr "$Int_MS" "$ave_MS_mli" "$Master_mli_width" "$rasmph_pwr_par" "$Int_MS_mph_bmp" 1.0 0.35 8
convert "$Int_MS_mph_bmp" $Flip_flop_choice -verbose "$Int_MS_mph_png"

Baseline_init="${Master_date}-${Slave_date}.base"
Baseline_perp="${Master_date}-${Slave_date}.perp.txt"
Master_flat_earth="${Master_date}-${Slave_date}.flat.earth.phase"
Master_flat_earth_par="${Master_date}-${Slave_date}.flat.earth.phase.par"

base_init "$Master_par" "$Slave_par" "$int_offset_par" "$Int_MS" "$Baseline_init" 0
base_perp "$Baseline_init" "$Master_par" "$int_offset_par" 1 > "$Baseline_perp"
phase_sim "$Master_par" "$int_offset_par" "$Baseline_init" - "$Master_flat_earth" 0 0
cp -- "$Master_par" "$Master_flat_earth_par"

Master_flat_earth_bmp="${Master_date}-${Slave_date}.flat.earth.phase.bmp"
Master_flat_earth_png="${Master_date}-${Slave_date}.flat.earth.phase.png"
rasdt_pwr "$Master_flat_earth" "$ave_MS_mli" "$Master_mli_width" "$rasdt_pwr_flt_par" "$Master_flat_earth_bmp"
convert "$Master_flat_earth_bmp" $Flip_flop_choice -verbose "$Master_flat_earth_png"

Int_MS_flt="${Master_date}-${Slave_date}.int.flt"
Int_MS_flt_bmp="${Master_date}-${Slave_date}.int.flt.bmp"
Int_MS_flt_png="${Master_date}-${Slave_date}.int.flt.png"
Int_MS_flt_mph_bmp="${Master_date}-${Slave_date}.int.flt.mph.bmp"
Int_MS_flt_mph_png="${Master_date}-${Slave_date}.int.flt.mph.png"

ph_slope_base "$Int_MS" "$Master_par" "$int_offset_par" "$Baseline_init" "$Int_MS_flt" 1 0
rasmph "$Int_MS_flt" "$Master_mli_width" "$rasmph_par" "$Int_MS_flt_bmp" 0
convert "$Int_MS_flt_bmp" $Flip_flop_choice -verbose "$Int_MS_flt_png"
rasmph_pwr "$Int_MS_flt" "$ave_MS_mli" "$Master_mli_width" "$rasmph_pwr_par" "$Int_MS_flt_mph_bmp"
convert "$Int_MS_flt_mph_bmp" $Flip_flop_choice -verbose "$Int_MS_flt_mph_png"

Int_MS_flt_sm="${Master_date}-${Slave_date}.int.flt.sm"
Int_MS_flt_sm_bmp="${Master_date}-${Slave_date}.int.flt.sm.bmp"
Int_MS_flt_sm_png="${Master_date}-${Slave_date}.int.flt.sm.png"
Int_MS_flt_sm_mph_bmp="${Master_date}-${Slave_date}.int.flt.sm.mph.bmp"
Int_MS_flt_sm_mph_png="${Master_date}-${Slave_date}.int.flt.sm.mph.png"

adf "$Int_MS_flt" "$Int_MS_flt_sm" - "$Master_mli_width" 0.5 32 3 - 0 - -
rasmph "$Int_MS_flt_sm" "$Master_mli_width" "$rasmph_par" "$Int_MS_flt_sm_bmp" 0
convert "$Int_MS_flt_sm_bmp" $Flip_flop_choice -verbose "$Int_MS_flt_sm_png"
rasmph_pwr "$Int_MS_flt_sm" "$ave_MS_mli" "$Master_mli_width" "$rasmph_pwr_par" "$Int_MS_flt_sm_mph_bmp"
convert "$Int_MS_flt_sm_mph_bmp" $Flip_flop_choice -verbose "$Int_MS_flt_sm_mph_png"

Cc_map="${Master_date}-${Slave_date}.cc"
Cc_map_bmp="${Master_date}-${Slave_date}.cc.mph.bmp"
Cc_map_png="${Master_date}-${Slave_date}.cc.mph.png"

cc_wave "$Int_MS_flt_sm" "$Master_mli" "$Slave_re_mli" "$Cc_map" "$Master_mli_width" 3 3 0
rasdt_pwr "$Cc_map" "$ave_MS_mli" "$Master_mli_width" "$rasdt_pwr_cc_par" "$Cc_map_bmp"
convert "$Cc_map_bmp" $Flip_flop_choice -verbose "$Cc_map_png"

echo "处理完成：$Master_date-$Slave_date"
