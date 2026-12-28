;; What the most a value can be decides (opt.c fold_cmp_most, pass_div_sign,
;; pass_ext_sign), and regalloc.inc's w_written for what loads leave.
;;
;;   REL_VALUE_N  value rel number N of its kind: 0, the most it can be less 1,
;;                that, 1 more, -1 and the least number there is.  It is a
;;                compare where some of what the value can be are on either
;;                side, and a constant elsewhere; mREL_* has the number first.
;;   long_*       widened by its sign, which costs nothing where there is none
;;   wide_*       what a load of a field, an element or a length has made,
;;                widened without one: the load has done that already
;;   div_* rem_*  of a counter, a mask, a length, or what a test has let by:
;;                a shift and a mask where it cannot be negative; *_may where
;;                it can, and *_down by a number below 0: signed as written
;;
;; $all calls each function of a value through a table that others may write
;; to, and hashes what they say.
;;
;; shape: lt_s_byte_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_byte_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_byte_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_byte_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_byte_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_byte_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_byte_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_byte_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_byte_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_byte_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_byte_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: mlt_byte \s(cmp|cset|cinc|tst)\s=0
;; shape: mge_byte \s(cmp|cset|cinc|tst)\s=0
;; shape: long_byte \ssxtw\s=0
;; shape: lt_s_mask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_mask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_mask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_mask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_mask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_mask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_mask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_mask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_mask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_mask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_mask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: mlt_mask \s(cmp|cset|cinc|tst)\s=0
;; shape: mge_mask \s(cmp|cset|cinc|tst)\s=0
;; shape: long_mask \ssxtw\s=0
;; shape: lt_s_half_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_half_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_half_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_half_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_half_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_half_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_half_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_half_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_half_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_half_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_half_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: mlt_half \s(cmp|cset|cinc|tst)\s=0
;; shape: mge_half \s(cmp|cset|cinc|tst)\s=0
;; shape: long_half \ssxtw\s=0
;; shape: lt_s_top_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_top_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_top_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_top_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_top_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_top_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_top_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_top_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_top_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_top_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_top_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_top_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_top_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_top_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: mlt_top \s(cmp|cset|cinc|tst)\s=0
;; shape: mge_top \s(cmp|cset|cinc|tst)\s=0
;; shape: long_top \ssxtw\s=1
;; shape: lt_s_lmask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lmask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lmask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lmask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lmask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lmask_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lmask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lmask_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lmask_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lmask_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lmask_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: mlt_lmask \s(cmp|cset|cinc|tst)\s=0
;; shape: mge_lmask \s(cmp|cset|cinc|tst)\s=0
;; shape: lt_s_lhalf_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_s_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lhalf_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: lt_u_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lhalf_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_s_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lhalf_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: le_u_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lhalf_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_s_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lhalf_2 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: gt_u_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lhalf_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_s_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lhalf_0 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lhalf_3 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lhalf_4 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: ge_u_lhalf_5 \s(cset|lsr|csel|cinc|tst|cmp|cmn|ldr|and)\s=0
;; shape: mlt_lhalf \s(cmp|cset|cinc|tst)\s=0
;; shape: mge_lhalf \s(cmp|cset|cinc|tst)\s=0
;; shape: long_signed \ssxtw\s=1
;; loop: rem_count_8 \s(smull|asr)\s=0
;; loop: rem_from_may_8 \s(smull|asr)\s=5
;; loop: rem_count_10 \s(smull|asr)\s=0
;; loop: rem_from_may_10 \s(smull|asr)\s=10
;; loop: rem_wraps_may \sasr\s=5
;; shape: rem_tested \sadd\s=1
;; shape: rem_by_byte \ssdiv\s=0
;; shape: rem_by_byte \sudiv\s=5
;; shape: rem_by_may \ssdiv\s=5
;; shape: rem_by_may \sudiv\s=0
;; shape: rem_may_by_byte \ssdiv\s=1
;; loop: rem_long \sasr\s=0
;; loop: div_count_8 \s(smull|asr)\s=0
;; loop: div_from_may_8 \s(smull|asr)\s=10
;; loop: div_count_10 \s(smull|asr)\s=0
;; loop: div_from_may_10 \s(smull|asr)\s=10
;; loop: div_wraps_may \sasr\s=10
;; shape: div_tested \sadd\s=1
;; shape: div_by_byte \ssdiv\s=0
;; shape: div_by_byte \sudiv\s=5
;; shape: div_by_may \ssdiv\s=5
;; shape: div_by_may \sudiv\s=0
;; shape: div_may_by_byte \ssdiv\s=1
;; loop: div_long \sasr\s=0
;; shape: wide_byte \smov\sw\d+,\sw\d+=0
;; shape: wide_half \smov\sw\d+,\sw\d+=0
;; shape: wide_word \smov\sw\d+,\sw\d+=0
;; shape: wide_elem \smov\sw\d+,\sw\d+=0
;; shape: wide_part \smov\sw\d+,\sw\d+=0
;; shape: wide_len \smov\sw\d+,\sw\d+=0
;;
;; run: all 0 => i64:-4341660467473328486
;; run: all 1 => i64:-3618882995761901098
;; run: all 5 => i64:-636794800055925478
;; run: all 254 => i64:3063186071551698376
;; run: all 255 => i64:4710987953714569476
;; run: all 256 => i64:-3995403130572289638
;; run: all 1022 => i64:172411865654968008
;; run: all 1023 => i64:-8162196133688444412
;; run: all 1024 => i64:-1678834608872327526
;; run: all 2147483647 => i64:-8652884379143382524
;; run: all 2147483648 => i64:3443681701053421210
;; run: all 4294967280 => i64:5770533075473378138
;; run: all 4294967295 => i64:-6234664095507555836
;; run: rem_count_8 -3 0 => i64:0
;; run: rem_count_8 0 0 => i64:0
;; run: rem_count_8 1 0 => i64:0
;; run: rem_count_8 7 0 => i64:30569571
;; run: rem_count_8 40 0 => i64:-5263044809339842540
;; run: rem_from_may_8 9 -20 => i64:-1399528954315061054
;; run: rem_from_may_8 30 3 => i64:2030988575159376848
;; run: rem_count_10 -3 0 => i64:0
;; run: rem_count_10 0 0 => i64:0
;; run: rem_count_10 1 0 => i64:0
;; run: rem_count_10 7 0 => i64:30569571
;; run: rem_count_10 40 0 => i64:-9138338026921078124
;; run: rem_from_may_10 9 -20 => i64:-2461261487255803634
;; run: rem_from_may_10 30 3 => i64:-4865463172996346352
;; run: rem_wraps_may -1342177280 0 => i64:2540847689632539
;; run: rem_down 40 0 => i64:-5263044809339842540
;; run: rem_len 0 0 => i64:0
;; run: rem_len 3 0 => i64:3
;; run: rem_len 4 0 => i64:0
;; run: rem_len 23 0 => i64:3
;; run: rem_tested -33 0 => i64:-1
;; run: rem_tested -1 0 => i64:-1
;; run: rem_tested 0 0 => i64:0
;; run: rem_tested 15 0 => i64:15
;; run: rem_tested 47 0 => i64:15
;; run: rem_by_byte 9 65 => i64:29377204036
;; run: rem_by_byte 9 66 => trap: integer divide by zero
;; run: rem_by_byte 0 66 => i64:0
;; run: rem_by_may 9 5 => i64:29377204036
;; run: rem_by_may 9 -5 => i64:29377204036
;; run: rem_by_may 9 -1 => i64:0
;; run: rem_by_may 9 0 => trap: integer divide by zero
;; run: rem_may_by_byte -7 65 => i64:-2
;; run: rem_may_by_byte 7 65 => i64:2
;; run: rem_long -3 => i64:0
;; run: rem_long 0 => i64:0
;; run: rem_long 40 => i64:-5263044809339842540
;; run: div_count_8 -3 0 => i64:0
;; run: div_count_8 0 0 => i64:0
;; run: div_count_8 1 0 => i64:0
;; run: div_count_8 7 0 => i64:0
;; run: div_count_8 40 0 => i64:-3929693032861457152
;; run: div_from_may_8 9 -20 => i64:-3079188199148423681
;; run: div_from_may_8 30 3 => i64:-5441623080001140064
;; run: div_count_10 -3 0 => i64:0
;; run: div_count_10 0 0 => i64:0
;; run: div_count_10 1 0 => i64:0
;; run: div_count_10 7 0 => i64:0
;; run: div_count_10 40 0 => i64:933123710210868160
;; run: div_from_may_10 9 -20 => i64:-6046526120766575010
;; run: div_from_may_10 30 3 => i64:25695525556570592
;; run: div_wraps_may -1342177280 0 => i64:6512729756562097121
;; run: div_down 40 0 => i64:3929693032861457152
;; run: div_len 0 0 => i64:0
;; run: div_len 3 0 => i64:0
;; run: div_len 4 0 => i64:1
;; run: div_len 23 0 => i64:5
;; run: div_tested -33 0 => i64:-2
;; run: div_tested -1 0 => i64:0
;; run: div_tested 0 0 => i64:0
;; run: div_tested 15 0 => i64:0
;; run: div_tested 47 0 => i64:2
;; run: div_by_byte 9 65 => i64:30784
;; run: div_by_byte 9 66 => trap: integer divide by zero
;; run: div_by_byte 0 66 => i64:0
;; run: div_by_may 9 5 => i64:30784
;; run: div_by_may 9 -5 => i64:-30784
;; run: div_by_may 9 -1 => i64:-29377357956
;; run: div_by_may 9 0 => trap: integer divide by zero
;; run: div_may_by_byte -7 65 => i64:-1
;; run: div_may_by_byte 7 65 => i64:1
;; run: div_long -3 => i64:0
;; run: div_long 0 => i64:0
;; run: div_long 40 => i64:-3929693032861457152
;; run: wide_byte 1 1 => i64:251
;; run: wide_byte 0 1 => i64:7
;; run: wide_half 1 1 => i64:4294967293
;; run: wide_half 0 1 => i64:9
;; run: wide_word 1 1 => i64:4294967291
;; run: wide_word 0 1 => i64:11
;; run: wide_elem 1 1 => i64:4294967289
;; run: wide_elem 0 1 => i64:13
;; run: wide_part 1 1 => i64:4294967287
;; run: wide_part 0 1 => i64:15
;; run: wide_len 1 1 => i64:2
;; run: wide_len 0 1 => i64:3
(module
  (memory 1)
  (data (i32.const 65) "\05\00")
  (type $a (array i8))
  (type $rec (struct (field $b (mut i8)) (field $h (mut i16)) (field $w (mut i32))))
  (type $words (array (mut i32))) (type $bytes (array (mut i8)))
  (type $short (func (result i32))) (type $long (func (result i64)))
  (table (export "calls") funcref (elem $lt_s_byte_0 $lt_s_byte_1 $lt_s_byte_2 $lt_s_byte_3 $lt_s_byte_4 $lt_s_byte_5 $lt_u_byte_0 $lt_u_byte_1 $lt_u_byte_2 $lt_u_byte_3 $lt_u_byte_4 $lt_u_byte_5 $le_s_byte_0 $le_s_byte_1 $le_s_byte_2 $le_s_byte_3 $le_s_byte_4 $le_s_byte_5 $le_u_byte_0 $le_u_byte_1 $le_u_byte_2 $le_u_byte_3 $le_u_byte_4 $le_u_byte_5 $gt_s_byte_0 $gt_s_byte_1 $gt_s_byte_2 $gt_s_byte_3 $gt_s_byte_4 $gt_s_byte_5 $gt_u_byte_0 $gt_u_byte_1 $gt_u_byte_2 $gt_u_byte_3 $gt_u_byte_4 $gt_u_byte_5 $ge_s_byte_0 $ge_s_byte_1 $ge_s_byte_2 $ge_s_byte_3 $ge_s_byte_4 $ge_s_byte_5 $ge_u_byte_0 $ge_u_byte_1 $ge_u_byte_2 $ge_u_byte_3 $ge_u_byte_4 $ge_u_byte_5 $mlt_byte $mge_byte $lt_s_mask_0 $lt_s_mask_1 $lt_s_mask_2 $lt_s_mask_3 $lt_s_mask_4 $lt_s_mask_5 $lt_u_mask_0 $lt_u_mask_1 $lt_u_mask_2 $lt_u_mask_3 $lt_u_mask_4 $lt_u_mask_5 $le_s_mask_0 $le_s_mask_1 $le_s_mask_2 $le_s_mask_3 $le_s_mask_4 $le_s_mask_5 $le_u_mask_0 $le_u_mask_1 $le_u_mask_2 $le_u_mask_3 $le_u_mask_4 $le_u_mask_5 $gt_s_mask_0 $gt_s_mask_1 $gt_s_mask_2 $gt_s_mask_3 $gt_s_mask_4 $gt_s_mask_5 $gt_u_mask_0 $gt_u_mask_1 $gt_u_mask_2 $gt_u_mask_3 $gt_u_mask_4 $gt_u_mask_5 $ge_s_mask_0 $ge_s_mask_1 $ge_s_mask_2 $ge_s_mask_3 $ge_s_mask_4 $ge_s_mask_5 $ge_u_mask_0 $ge_u_mask_1 $ge_u_mask_2 $ge_u_mask_3 $ge_u_mask_4 $ge_u_mask_5 $mlt_mask $mge_mask $lt_s_half_0 $lt_s_half_1 $lt_s_half_2 $lt_s_half_3 $lt_s_half_4 $lt_s_half_5 $lt_u_half_0 $lt_u_half_1 $lt_u_half_2 $lt_u_half_3 $lt_u_half_4 $lt_u_half_5 $le_s_half_0 $le_s_half_1 $le_s_half_2 $le_s_half_3 $le_s_half_4 $le_s_half_5 $le_u_half_0 $le_u_half_1 $le_u_half_2 $le_u_half_3 $le_u_half_4 $le_u_half_5 $gt_s_half_0 $gt_s_half_1 $gt_s_half_2 $gt_s_half_3 $gt_s_half_4 $gt_s_half_5 $gt_u_half_0 $gt_u_half_1 $gt_u_half_2 $gt_u_half_3 $gt_u_half_4 $gt_u_half_5 $ge_s_half_0 $ge_s_half_1 $ge_s_half_2 $ge_s_half_3 $ge_s_half_4 $ge_s_half_5 $ge_u_half_0 $ge_u_half_1 $ge_u_half_2 $ge_u_half_3 $ge_u_half_4 $ge_u_half_5 $mlt_half $mge_half $lt_s_top_0 $lt_s_top_1 $lt_s_top_2 $lt_s_top_3 $lt_s_top_4 $lt_s_top_5 $lt_u_top_0 $lt_u_top_1 $lt_u_top_2 $lt_u_top_3 $lt_u_top_4 $lt_u_top_5 $le_s_top_0 $le_s_top_1 $le_s_top_2 $le_s_top_3 $le_s_top_4 $le_s_top_5 $le_u_top_0 $le_u_top_1 $le_u_top_2 $le_u_top_3 $le_u_top_4 $le_u_top_5 $gt_s_top_0 $gt_s_top_1 $gt_s_top_2 $gt_s_top_3 $gt_s_top_4 $gt_s_top_5 $gt_u_top_0 $gt_u_top_1 $gt_u_top_2 $gt_u_top_3 $gt_u_top_4 $gt_u_top_5 $ge_s_top_0 $ge_s_top_1 $ge_s_top_2 $ge_s_top_3 $ge_s_top_4 $ge_s_top_5 $ge_u_top_0 $ge_u_top_1 $ge_u_top_2 $ge_u_top_3 $ge_u_top_4 $ge_u_top_5 $mlt_top $mge_top $lt_s_lmask_0 $lt_s_lmask_1 $lt_s_lmask_2 $lt_s_lmask_3 $lt_s_lmask_4 $lt_s_lmask_5 $lt_u_lmask_0 $lt_u_lmask_1 $lt_u_lmask_2 $lt_u_lmask_3 $lt_u_lmask_4 $lt_u_lmask_5 $le_s_lmask_0 $le_s_lmask_1 $le_s_lmask_2 $le_s_lmask_3 $le_s_lmask_4 $le_s_lmask_5 $le_u_lmask_0 $le_u_lmask_1 $le_u_lmask_2 $le_u_lmask_3 $le_u_lmask_4 $le_u_lmask_5 $gt_s_lmask_0 $gt_s_lmask_1 $gt_s_lmask_2 $gt_s_lmask_3 $gt_s_lmask_4 $gt_s_lmask_5 $gt_u_lmask_0 $gt_u_lmask_1 $gt_u_lmask_2 $gt_u_lmask_3 $gt_u_lmask_4 $gt_u_lmask_5 $ge_s_lmask_0 $ge_s_lmask_1 $ge_s_lmask_2 $ge_s_lmask_3 $ge_s_lmask_4 $ge_s_lmask_5 $ge_u_lmask_0 $ge_u_lmask_1 $ge_u_lmask_2 $ge_u_lmask_3 $ge_u_lmask_4 $ge_u_lmask_5 $mlt_lmask $mge_lmask $lt_s_lhalf_0 $lt_s_lhalf_1 $lt_s_lhalf_2 $lt_s_lhalf_3 $lt_s_lhalf_4 $lt_s_lhalf_5 $lt_u_lhalf_0 $lt_u_lhalf_1 $lt_u_lhalf_2 $lt_u_lhalf_3 $lt_u_lhalf_4 $lt_u_lhalf_5 $le_s_lhalf_0 $le_s_lhalf_1 $le_s_lhalf_2 $le_s_lhalf_3 $le_s_lhalf_4 $le_s_lhalf_5 $le_u_lhalf_0 $le_u_lhalf_1 $le_u_lhalf_2 $le_u_lhalf_3 $le_u_lhalf_4 $le_u_lhalf_5 $gt_s_lhalf_0 $gt_s_lhalf_1 $gt_s_lhalf_2 $gt_s_lhalf_3 $gt_s_lhalf_4 $gt_s_lhalf_5 $gt_u_lhalf_0 $gt_u_lhalf_1 $gt_u_lhalf_2 $gt_u_lhalf_3 $gt_u_lhalf_4 $gt_u_lhalf_5 $ge_s_lhalf_0 $ge_s_lhalf_1 $ge_s_lhalf_2 $ge_s_lhalf_3 $ge_s_lhalf_4 $ge_s_lhalf_5 $ge_u_lhalf_0 $ge_u_lhalf_1 $ge_u_lhalf_2 $ge_u_lhalf_3 $ge_u_lhalf_4 $ge_u_lhalf_5 $mlt_lhalf $mge_lhalf $long_byte $long_mask $long_half $long_top $long_signed))
  (global $x (mut i32) (i32.const 0)) (global $l (mut i64) (i64.const 0))
  (global $r1 (mut (ref $rec)) (struct.new $rec (i32.const 251) (i32.const -3) (i32.const -5)))
  (global $r2 (mut (ref $rec)) (struct.new $rec (i32.const 7) (i32.const 9) (i32.const 11)))
  (global $w1 (mut (ref $words)) (array.new_fixed $words 2 (i32.const 0) (i32.const -7)))
  (global $w2 (mut (ref $words)) (array.new_fixed $words 2 (i32.const 0) (i32.const 13)))
  (global $b1 (mut (ref $bytes)) (array.new_fixed $bytes 2 (i32.const 0) (i32.const -9)))
  (global $b2 (mut (ref $bytes)) (array.new_fixed $bytes 3 (i32.const 0) (i32.const 15) (i32.const 0)))
  (func (export "put") (param $r (ref $rec)) (param $w (ref $words)) (param $b (ref $bytes)) (param $v i32)
    (struct.set $rec $b (local.get $r) (local.get $v))
    (struct.set $rec $h (local.get $r) (local.get $v))
    (struct.set $rec $w (local.get $r) (local.get $v))
    (array.set $words (local.get $w) (local.get $v) (local.get $v))
    (array.set $bytes (local.get $b) (local.get $v) (local.get $v))
    (global.set $r1 (local.get $r)) (global.set $r2 (local.get $r))
    (global.set $w1 (local.get $w)) (global.set $w2 (local.get $w))
    (global.set $b1 (local.get $b)) (global.set $b2 (local.get $b)))
  (func $lt_s_byte_0 (export "lt_s_byte_0") (type $short) (i32.add (i32.shl (i32.lt_s (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 0)))
  (func $lt_s_byte_1 (export "lt_s_byte_1") (type $short) (i32.add (i32.shl (i32.lt_s (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 1)))
  (func $lt_s_byte_2 (export "lt_s_byte_2") (type $short) (i32.add (i32.shl (i32.lt_s (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 2)))
  (func $lt_s_byte_3 (export "lt_s_byte_3") (type $short) (i32.add (i32.shl (i32.lt_s (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 3)))
  (func $lt_s_byte_4 (export "lt_s_byte_4") (type $short) (i32.add (i32.shl (i32.lt_s (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 4)))
  (func $lt_s_byte_5 (export "lt_s_byte_5") (type $short) (i32.add (i32.shl (i32.lt_s (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 5)))
  (func $lt_u_byte_0 (export "lt_u_byte_0") (type $short) (i32.add (i32.shl (i32.lt_u (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 6)))
  (func $lt_u_byte_1 (export "lt_u_byte_1") (type $short) (i32.add (i32.shl (i32.lt_u (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 7)))
  (func $lt_u_byte_2 (export "lt_u_byte_2") (type $short) (i32.add (i32.shl (i32.lt_u (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 8)))
  (func $lt_u_byte_3 (export "lt_u_byte_3") (type $short) (i32.add (i32.shl (i32.lt_u (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 9)))
  (func $lt_u_byte_4 (export "lt_u_byte_4") (type $short) (i32.add (i32.shl (i32.lt_u (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 10)))
  (func $lt_u_byte_5 (export "lt_u_byte_5") (type $short) (i32.add (i32.shl (i32.lt_u (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 11)))
  (func $le_s_byte_0 (export "le_s_byte_0") (type $short) (i32.add (i32.shl (i32.le_s (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 12)))
  (func $le_s_byte_1 (export "le_s_byte_1") (type $short) (i32.add (i32.shl (i32.le_s (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 13)))
  (func $le_s_byte_2 (export "le_s_byte_2") (type $short) (i32.add (i32.shl (i32.le_s (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 14)))
  (func $le_s_byte_3 (export "le_s_byte_3") (type $short) (i32.add (i32.shl (i32.le_s (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 15)))
  (func $le_s_byte_4 (export "le_s_byte_4") (type $short) (i32.add (i32.shl (i32.le_s (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 16)))
  (func $le_s_byte_5 (export "le_s_byte_5") (type $short) (i32.add (i32.shl (i32.le_s (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 17)))
  (func $le_u_byte_0 (export "le_u_byte_0") (type $short) (i32.add (i32.shl (i32.le_u (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 18)))
  (func $le_u_byte_1 (export "le_u_byte_1") (type $short) (i32.add (i32.shl (i32.le_u (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 19)))
  (func $le_u_byte_2 (export "le_u_byte_2") (type $short) (i32.add (i32.shl (i32.le_u (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 20)))
  (func $le_u_byte_3 (export "le_u_byte_3") (type $short) (i32.add (i32.shl (i32.le_u (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 21)))
  (func $le_u_byte_4 (export "le_u_byte_4") (type $short) (i32.add (i32.shl (i32.le_u (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 22)))
  (func $le_u_byte_5 (export "le_u_byte_5") (type $short) (i32.add (i32.shl (i32.le_u (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 23)))
  (func $gt_s_byte_0 (export "gt_s_byte_0") (type $short) (i32.add (i32.shl (i32.gt_s (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 24)))
  (func $gt_s_byte_1 (export "gt_s_byte_1") (type $short) (i32.add (i32.shl (i32.gt_s (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 25)))
  (func $gt_s_byte_2 (export "gt_s_byte_2") (type $short) (i32.add (i32.shl (i32.gt_s (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 26)))
  (func $gt_s_byte_3 (export "gt_s_byte_3") (type $short) (i32.add (i32.shl (i32.gt_s (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 27)))
  (func $gt_s_byte_4 (export "gt_s_byte_4") (type $short) (i32.add (i32.shl (i32.gt_s (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 28)))
  (func $gt_s_byte_5 (export "gt_s_byte_5") (type $short) (i32.add (i32.shl (i32.gt_s (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 29)))
  (func $gt_u_byte_0 (export "gt_u_byte_0") (type $short) (i32.add (i32.shl (i32.gt_u (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 30)))
  (func $gt_u_byte_1 (export "gt_u_byte_1") (type $short) (i32.add (i32.shl (i32.gt_u (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 31)))
  (func $gt_u_byte_2 (export "gt_u_byte_2") (type $short) (i32.add (i32.shl (i32.gt_u (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 32)))
  (func $gt_u_byte_3 (export "gt_u_byte_3") (type $short) (i32.add (i32.shl (i32.gt_u (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 33)))
  (func $gt_u_byte_4 (export "gt_u_byte_4") (type $short) (i32.add (i32.shl (i32.gt_u (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 34)))
  (func $gt_u_byte_5 (export "gt_u_byte_5") (type $short) (i32.add (i32.shl (i32.gt_u (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 35)))
  (func $ge_s_byte_0 (export "ge_s_byte_0") (type $short) (i32.add (i32.shl (i32.ge_s (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 36)))
  (func $ge_s_byte_1 (export "ge_s_byte_1") (type $short) (i32.add (i32.shl (i32.ge_s (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 37)))
  (func $ge_s_byte_2 (export "ge_s_byte_2") (type $short) (i32.add (i32.shl (i32.ge_s (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 38)))
  (func $ge_s_byte_3 (export "ge_s_byte_3") (type $short) (i32.add (i32.shl (i32.ge_s (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 39)))
  (func $ge_s_byte_4 (export "ge_s_byte_4") (type $short) (i32.add (i32.shl (i32.ge_s (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 40)))
  (func $ge_s_byte_5 (export "ge_s_byte_5") (type $short) (i32.add (i32.shl (i32.ge_s (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 41)))
  (func $ge_u_byte_0 (export "ge_u_byte_0") (type $short) (i32.add (i32.shl (i32.ge_u (i32.load8_u (i32.const 64)) (i32.const 0)) (i32.const 12)) (i32.const 42)))
  (func $ge_u_byte_1 (export "ge_u_byte_1") (type $short) (i32.add (i32.shl (i32.ge_u (i32.load8_u (i32.const 64)) (i32.const 254)) (i32.const 12)) (i32.const 43)))
  (func $ge_u_byte_2 (export "ge_u_byte_2") (type $short) (i32.add (i32.shl (i32.ge_u (i32.load8_u (i32.const 64)) (i32.const 255)) (i32.const 12)) (i32.const 44)))
  (func $ge_u_byte_3 (export "ge_u_byte_3") (type $short) (i32.add (i32.shl (i32.ge_u (i32.load8_u (i32.const 64)) (i32.const 256)) (i32.const 12)) (i32.const 45)))
  (func $ge_u_byte_4 (export "ge_u_byte_4") (type $short) (i32.add (i32.shl (i32.ge_u (i32.load8_u (i32.const 64)) (i32.const -1)) (i32.const 12)) (i32.const 46)))
  (func $ge_u_byte_5 (export "ge_u_byte_5") (type $short) (i32.add (i32.shl (i32.ge_u (i32.load8_u (i32.const 64)) (i32.const -2147483648)) (i32.const 12)) (i32.const 47)))
  (func $mlt_byte (export "mlt_byte") (type $short) (i32.add (i32.shl (i32.lt_u (i32.const 255) (i32.load8_u (i32.const 64))) (i32.const 12)) (i32.const 48)))
  (func $mge_byte (export "mge_byte") (type $short) (i32.add (i32.shl (i32.ge_u (i32.const 255) (i32.load8_u (i32.const 64))) (i32.const 12)) (i32.const 49)))
  (func $lt_s_mask_0 (export "lt_s_mask_0") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 51)))
  (func $lt_s_mask_1 (export "lt_s_mask_1") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 52)))
  (func $lt_s_mask_2 (export "lt_s_mask_2") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 53)))
  (func $lt_s_mask_3 (export "lt_s_mask_3") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 54)))
  (func $lt_s_mask_4 (export "lt_s_mask_4") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 55)))
  (func $lt_s_mask_5 (export "lt_s_mask_5") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 56)))
  (func $lt_u_mask_0 (export "lt_u_mask_0") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 57)))
  (func $lt_u_mask_1 (export "lt_u_mask_1") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 58)))
  (func $lt_u_mask_2 (export "lt_u_mask_2") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 59)))
  (func $lt_u_mask_3 (export "lt_u_mask_3") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 60)))
  (func $lt_u_mask_4 (export "lt_u_mask_4") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 61)))
  (func $lt_u_mask_5 (export "lt_u_mask_5") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 62)))
  (func $le_s_mask_0 (export "le_s_mask_0") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 63)))
  (func $le_s_mask_1 (export "le_s_mask_1") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 64)))
  (func $le_s_mask_2 (export "le_s_mask_2") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 65)))
  (func $le_s_mask_3 (export "le_s_mask_3") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 66)))
  (func $le_s_mask_4 (export "le_s_mask_4") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 67)))
  (func $le_s_mask_5 (export "le_s_mask_5") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 68)))
  (func $le_u_mask_0 (export "le_u_mask_0") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 69)))
  (func $le_u_mask_1 (export "le_u_mask_1") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 70)))
  (func $le_u_mask_2 (export "le_u_mask_2") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 71)))
  (func $le_u_mask_3 (export "le_u_mask_3") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 72)))
  (func $le_u_mask_4 (export "le_u_mask_4") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 73)))
  (func $le_u_mask_5 (export "le_u_mask_5") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 74)))
  (func $gt_s_mask_0 (export "gt_s_mask_0") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 75)))
  (func $gt_s_mask_1 (export "gt_s_mask_1") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 76)))
  (func $gt_s_mask_2 (export "gt_s_mask_2") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 77)))
  (func $gt_s_mask_3 (export "gt_s_mask_3") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 78)))
  (func $gt_s_mask_4 (export "gt_s_mask_4") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 79)))
  (func $gt_s_mask_5 (export "gt_s_mask_5") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 80)))
  (func $gt_u_mask_0 (export "gt_u_mask_0") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 81)))
  (func $gt_u_mask_1 (export "gt_u_mask_1") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 82)))
  (func $gt_u_mask_2 (export "gt_u_mask_2") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 83)))
  (func $gt_u_mask_3 (export "gt_u_mask_3") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 84)))
  (func $gt_u_mask_4 (export "gt_u_mask_4") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 85)))
  (func $gt_u_mask_5 (export "gt_u_mask_5") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 86)))
  (func $ge_s_mask_0 (export "ge_s_mask_0") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 87)))
  (func $ge_s_mask_1 (export "ge_s_mask_1") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 88)))
  (func $ge_s_mask_2 (export "ge_s_mask_2") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 89)))
  (func $ge_s_mask_3 (export "ge_s_mask_3") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 90)))
  (func $ge_s_mask_4 (export "ge_s_mask_4") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 91)))
  (func $ge_s_mask_5 (export "ge_s_mask_5") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 92)))
  (func $ge_u_mask_0 (export "ge_u_mask_0") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 0)) (i32.const 12)) (i32.const 93)))
  (func $ge_u_mask_1 (export "ge_u_mask_1") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1022)) (i32.const 12)) (i32.const 94)))
  (func $ge_u_mask_2 (export "ge_u_mask_2") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1023)) (i32.const 12)) (i32.const 95)))
  (func $ge_u_mask_3 (export "ge_u_mask_3") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const 1023)) (i32.const 1024)) (i32.const 12)) (i32.const 96)))
  (func $ge_u_mask_4 (export "ge_u_mask_4") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -1)) (i32.const 12)) (i32.const 97)))
  (func $ge_u_mask_5 (export "ge_u_mask_5") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const 1023)) (i32.const -2147483648)) (i32.const 12)) (i32.const 98)))
  (func $mlt_mask (export "mlt_mask") (type $short) (i32.add (i32.shl (i32.lt_u (i32.const 1023) (i32.and (global.get $x) (i32.const 1023))) (i32.const 12)) (i32.const 99)))
  (func $mge_mask (export "mge_mask") (type $short) (i32.add (i32.shl (i32.ge_u (i32.const 1023) (i32.and (global.get $x) (i32.const 1023))) (i32.const 12)) (i32.const 100)))
  (func $lt_s_half_0 (export "lt_s_half_0") (type $short) (i32.add (i32.shl (i32.lt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 102)))
  (func $lt_s_half_1 (export "lt_s_half_1") (type $short) (i32.add (i32.shl (i32.lt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 103)))
  (func $lt_s_half_2 (export "lt_s_half_2") (type $short) (i32.add (i32.shl (i32.lt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 104)))
  (func $lt_s_half_3 (export "lt_s_half_3") (type $short) (i32.add (i32.shl (i32.lt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 105)))
  (func $lt_s_half_4 (export "lt_s_half_4") (type $short) (i32.add (i32.shl (i32.lt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 106)))
  (func $lt_s_half_5 (export "lt_s_half_5") (type $short) (i32.add (i32.shl (i32.lt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 107)))
  (func $lt_u_half_0 (export "lt_u_half_0") (type $short) (i32.add (i32.shl (i32.lt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 108)))
  (func $lt_u_half_1 (export "lt_u_half_1") (type $short) (i32.add (i32.shl (i32.lt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 109)))
  (func $lt_u_half_2 (export "lt_u_half_2") (type $short) (i32.add (i32.shl (i32.lt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 110)))
  (func $lt_u_half_3 (export "lt_u_half_3") (type $short) (i32.add (i32.shl (i32.lt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 111)))
  (func $lt_u_half_4 (export "lt_u_half_4") (type $short) (i32.add (i32.shl (i32.lt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 112)))
  (func $lt_u_half_5 (export "lt_u_half_5") (type $short) (i32.add (i32.shl (i32.lt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 113)))
  (func $le_s_half_0 (export "le_s_half_0") (type $short) (i32.add (i32.shl (i32.le_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 114)))
  (func $le_s_half_1 (export "le_s_half_1") (type $short) (i32.add (i32.shl (i32.le_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 115)))
  (func $le_s_half_2 (export "le_s_half_2") (type $short) (i32.add (i32.shl (i32.le_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 116)))
  (func $le_s_half_3 (export "le_s_half_3") (type $short) (i32.add (i32.shl (i32.le_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 117)))
  (func $le_s_half_4 (export "le_s_half_4") (type $short) (i32.add (i32.shl (i32.le_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 118)))
  (func $le_s_half_5 (export "le_s_half_5") (type $short) (i32.add (i32.shl (i32.le_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 119)))
  (func $le_u_half_0 (export "le_u_half_0") (type $short) (i32.add (i32.shl (i32.le_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 120)))
  (func $le_u_half_1 (export "le_u_half_1") (type $short) (i32.add (i32.shl (i32.le_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 121)))
  (func $le_u_half_2 (export "le_u_half_2") (type $short) (i32.add (i32.shl (i32.le_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 122)))
  (func $le_u_half_3 (export "le_u_half_3") (type $short) (i32.add (i32.shl (i32.le_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 123)))
  (func $le_u_half_4 (export "le_u_half_4") (type $short) (i32.add (i32.shl (i32.le_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 124)))
  (func $le_u_half_5 (export "le_u_half_5") (type $short) (i32.add (i32.shl (i32.le_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 125)))
  (func $gt_s_half_0 (export "gt_s_half_0") (type $short) (i32.add (i32.shl (i32.gt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 126)))
  (func $gt_s_half_1 (export "gt_s_half_1") (type $short) (i32.add (i32.shl (i32.gt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 127)))
  (func $gt_s_half_2 (export "gt_s_half_2") (type $short) (i32.add (i32.shl (i32.gt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 128)))
  (func $gt_s_half_3 (export "gt_s_half_3") (type $short) (i32.add (i32.shl (i32.gt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 129)))
  (func $gt_s_half_4 (export "gt_s_half_4") (type $short) (i32.add (i32.shl (i32.gt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 130)))
  (func $gt_s_half_5 (export "gt_s_half_5") (type $short) (i32.add (i32.shl (i32.gt_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 131)))
  (func $gt_u_half_0 (export "gt_u_half_0") (type $short) (i32.add (i32.shl (i32.gt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 132)))
  (func $gt_u_half_1 (export "gt_u_half_1") (type $short) (i32.add (i32.shl (i32.gt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 133)))
  (func $gt_u_half_2 (export "gt_u_half_2") (type $short) (i32.add (i32.shl (i32.gt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 134)))
  (func $gt_u_half_3 (export "gt_u_half_3") (type $short) (i32.add (i32.shl (i32.gt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 135)))
  (func $gt_u_half_4 (export "gt_u_half_4") (type $short) (i32.add (i32.shl (i32.gt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 136)))
  (func $gt_u_half_5 (export "gt_u_half_5") (type $short) (i32.add (i32.shl (i32.gt_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 137)))
  (func $ge_s_half_0 (export "ge_s_half_0") (type $short) (i32.add (i32.shl (i32.ge_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 138)))
  (func $ge_s_half_1 (export "ge_s_half_1") (type $short) (i32.add (i32.shl (i32.ge_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 139)))
  (func $ge_s_half_2 (export "ge_s_half_2") (type $short) (i32.add (i32.shl (i32.ge_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 140)))
  (func $ge_s_half_3 (export "ge_s_half_3") (type $short) (i32.add (i32.shl (i32.ge_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 141)))
  (func $ge_s_half_4 (export "ge_s_half_4") (type $short) (i32.add (i32.shl (i32.ge_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 142)))
  (func $ge_s_half_5 (export "ge_s_half_5") (type $short) (i32.add (i32.shl (i32.ge_s (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 143)))
  (func $ge_u_half_0 (export "ge_u_half_0") (type $short) (i32.add (i32.shl (i32.ge_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 0)) (i32.const 12)) (i32.const 144)))
  (func $ge_u_half_1 (export "ge_u_half_1") (type $short) (i32.add (i32.shl (i32.ge_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483646)) (i32.const 12)) (i32.const 145)))
  (func $ge_u_half_2 (export "ge_u_half_2") (type $short) (i32.add (i32.shl (i32.ge_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const 2147483647)) (i32.const 12)) (i32.const 146)))
  (func $ge_u_half_3 (export "ge_u_half_3") (type $short) (i32.add (i32.shl (i32.ge_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 147)))
  (func $ge_u_half_4 (export "ge_u_half_4") (type $short) (i32.add (i32.shl (i32.ge_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -1)) (i32.const 12)) (i32.const 148)))
  (func $ge_u_half_5 (export "ge_u_half_5") (type $short) (i32.add (i32.shl (i32.ge_u (i32.shr_u (global.get $x) (i32.const 1)) (i32.const -2147483648)) (i32.const 12)) (i32.const 149)))
  (func $mlt_half (export "mlt_half") (type $short) (i32.add (i32.shl (i32.lt_u (i32.const 2147483647) (i32.shr_u (global.get $x) (i32.const 1))) (i32.const 12)) (i32.const 150)))
  (func $mge_half (export "mge_half") (type $short) (i32.add (i32.shl (i32.ge_u (i32.const 2147483647) (i32.shr_u (global.get $x) (i32.const 1))) (i32.const 12)) (i32.const 151)))
  (func $lt_s_top_0 (export "lt_s_top_0") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 153)))
  (func $lt_s_top_1 (export "lt_s_top_1") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 154)))
  (func $lt_s_top_2 (export "lt_s_top_2") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 155)))
  (func $lt_s_top_3 (export "lt_s_top_3") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 156)))
  (func $lt_s_top_4 (export "lt_s_top_4") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 157)))
  (func $lt_s_top_5 (export "lt_s_top_5") (type $short) (i32.add (i32.shl (i32.lt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 158)))
  (func $lt_u_top_0 (export "lt_u_top_0") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 159)))
  (func $lt_u_top_1 (export "lt_u_top_1") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 160)))
  (func $lt_u_top_2 (export "lt_u_top_2") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 161)))
  (func $lt_u_top_3 (export "lt_u_top_3") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 162)))
  (func $lt_u_top_4 (export "lt_u_top_4") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 163)))
  (func $lt_u_top_5 (export "lt_u_top_5") (type $short) (i32.add (i32.shl (i32.lt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 164)))
  (func $le_s_top_0 (export "le_s_top_0") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 165)))
  (func $le_s_top_1 (export "le_s_top_1") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 166)))
  (func $le_s_top_2 (export "le_s_top_2") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 167)))
  (func $le_s_top_3 (export "le_s_top_3") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 168)))
  (func $le_s_top_4 (export "le_s_top_4") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 169)))
  (func $le_s_top_5 (export "le_s_top_5") (type $short) (i32.add (i32.shl (i32.le_s (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 170)))
  (func $le_u_top_0 (export "le_u_top_0") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 171)))
  (func $le_u_top_1 (export "le_u_top_1") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 172)))
  (func $le_u_top_2 (export "le_u_top_2") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 173)))
  (func $le_u_top_3 (export "le_u_top_3") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 174)))
  (func $le_u_top_4 (export "le_u_top_4") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 175)))
  (func $le_u_top_5 (export "le_u_top_5") (type $short) (i32.add (i32.shl (i32.le_u (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 176)))
  (func $gt_s_top_0 (export "gt_s_top_0") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 177)))
  (func $gt_s_top_1 (export "gt_s_top_1") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 178)))
  (func $gt_s_top_2 (export "gt_s_top_2") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 179)))
  (func $gt_s_top_3 (export "gt_s_top_3") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 180)))
  (func $gt_s_top_4 (export "gt_s_top_4") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 181)))
  (func $gt_s_top_5 (export "gt_s_top_5") (type $short) (i32.add (i32.shl (i32.gt_s (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 182)))
  (func $gt_u_top_0 (export "gt_u_top_0") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 183)))
  (func $gt_u_top_1 (export "gt_u_top_1") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 184)))
  (func $gt_u_top_2 (export "gt_u_top_2") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 185)))
  (func $gt_u_top_3 (export "gt_u_top_3") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 186)))
  (func $gt_u_top_4 (export "gt_u_top_4") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 187)))
  (func $gt_u_top_5 (export "gt_u_top_5") (type $short) (i32.add (i32.shl (i32.gt_u (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 188)))
  (func $ge_s_top_0 (export "ge_s_top_0") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 189)))
  (func $ge_s_top_1 (export "ge_s_top_1") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 190)))
  (func $ge_s_top_2 (export "ge_s_top_2") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 191)))
  (func $ge_s_top_3 (export "ge_s_top_3") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 192)))
  (func $ge_s_top_4 (export "ge_s_top_4") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 193)))
  (func $ge_s_top_5 (export "ge_s_top_5") (type $short) (i32.add (i32.shl (i32.ge_s (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 194)))
  (func $ge_u_top_0 (export "ge_u_top_0") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const -16)) (i32.const 0)) (i32.const 12)) (i32.const 195)))
  (func $ge_u_top_1 (export "ge_u_top_1") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const -16)) (i32.const -17)) (i32.const 12)) (i32.const 196)))
  (func $ge_u_top_2 (export "ge_u_top_2") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const -16)) (i32.const -16)) (i32.const 12)) (i32.const 197)))
  (func $ge_u_top_3 (export "ge_u_top_3") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const -16)) (i32.const -15)) (i32.const 12)) (i32.const 198)))
  (func $ge_u_top_4 (export "ge_u_top_4") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const -16)) (i32.const -1)) (i32.const 12)) (i32.const 199)))
  (func $ge_u_top_5 (export "ge_u_top_5") (type $short) (i32.add (i32.shl (i32.ge_u (i32.and (global.get $x) (i32.const -16)) (i32.const -2147483648)) (i32.const 12)) (i32.const 200)))
  (func $mlt_top (export "mlt_top") (type $short) (i32.add (i32.shl (i32.lt_u (i32.const -16) (i32.and (global.get $x) (i32.const -16))) (i32.const 12)) (i32.const 201)))
  (func $mge_top (export "mge_top") (type $short) (i32.add (i32.shl (i32.ge_u (i32.const -16) (i32.and (global.get $x) (i32.const -16))) (i32.const 12)) (i32.const 202)))
  (func $lt_s_lmask_0 (export "lt_s_lmask_0") (type $short) (i32.add (i32.shl (i64.lt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 204)))
  (func $lt_s_lmask_1 (export "lt_s_lmask_1") (type $short) (i32.add (i32.shl (i64.lt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 205)))
  (func $lt_s_lmask_2 (export "lt_s_lmask_2") (type $short) (i32.add (i32.shl (i64.lt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 206)))
  (func $lt_s_lmask_3 (export "lt_s_lmask_3") (type $short) (i32.add (i32.shl (i64.lt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 207)))
  (func $lt_s_lmask_4 (export "lt_s_lmask_4") (type $short) (i32.add (i32.shl (i64.lt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 208)))
  (func $lt_s_lmask_5 (export "lt_s_lmask_5") (type $short) (i32.add (i32.shl (i64.lt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 209)))
  (func $lt_u_lmask_0 (export "lt_u_lmask_0") (type $short) (i32.add (i32.shl (i64.lt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 210)))
  (func $lt_u_lmask_1 (export "lt_u_lmask_1") (type $short) (i32.add (i32.shl (i64.lt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 211)))
  (func $lt_u_lmask_2 (export "lt_u_lmask_2") (type $short) (i32.add (i32.shl (i64.lt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 212)))
  (func $lt_u_lmask_3 (export "lt_u_lmask_3") (type $short) (i32.add (i32.shl (i64.lt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 213)))
  (func $lt_u_lmask_4 (export "lt_u_lmask_4") (type $short) (i32.add (i32.shl (i64.lt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 214)))
  (func $lt_u_lmask_5 (export "lt_u_lmask_5") (type $short) (i32.add (i32.shl (i64.lt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 215)))
  (func $le_s_lmask_0 (export "le_s_lmask_0") (type $short) (i32.add (i32.shl (i64.le_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 216)))
  (func $le_s_lmask_1 (export "le_s_lmask_1") (type $short) (i32.add (i32.shl (i64.le_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 217)))
  (func $le_s_lmask_2 (export "le_s_lmask_2") (type $short) (i32.add (i32.shl (i64.le_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 218)))
  (func $le_s_lmask_3 (export "le_s_lmask_3") (type $short) (i32.add (i32.shl (i64.le_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 219)))
  (func $le_s_lmask_4 (export "le_s_lmask_4") (type $short) (i32.add (i32.shl (i64.le_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 220)))
  (func $le_s_lmask_5 (export "le_s_lmask_5") (type $short) (i32.add (i32.shl (i64.le_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 221)))
  (func $le_u_lmask_0 (export "le_u_lmask_0") (type $short) (i32.add (i32.shl (i64.le_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 222)))
  (func $le_u_lmask_1 (export "le_u_lmask_1") (type $short) (i32.add (i32.shl (i64.le_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 223)))
  (func $le_u_lmask_2 (export "le_u_lmask_2") (type $short) (i32.add (i32.shl (i64.le_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 224)))
  (func $le_u_lmask_3 (export "le_u_lmask_3") (type $short) (i32.add (i32.shl (i64.le_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 225)))
  (func $le_u_lmask_4 (export "le_u_lmask_4") (type $short) (i32.add (i32.shl (i64.le_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 226)))
  (func $le_u_lmask_5 (export "le_u_lmask_5") (type $short) (i32.add (i32.shl (i64.le_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 227)))
  (func $gt_s_lmask_0 (export "gt_s_lmask_0") (type $short) (i32.add (i32.shl (i64.gt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 228)))
  (func $gt_s_lmask_1 (export "gt_s_lmask_1") (type $short) (i32.add (i32.shl (i64.gt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 229)))
  (func $gt_s_lmask_2 (export "gt_s_lmask_2") (type $short) (i32.add (i32.shl (i64.gt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 230)))
  (func $gt_s_lmask_3 (export "gt_s_lmask_3") (type $short) (i32.add (i32.shl (i64.gt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 231)))
  (func $gt_s_lmask_4 (export "gt_s_lmask_4") (type $short) (i32.add (i32.shl (i64.gt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 232)))
  (func $gt_s_lmask_5 (export "gt_s_lmask_5") (type $short) (i32.add (i32.shl (i64.gt_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 233)))
  (func $gt_u_lmask_0 (export "gt_u_lmask_0") (type $short) (i32.add (i32.shl (i64.gt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 234)))
  (func $gt_u_lmask_1 (export "gt_u_lmask_1") (type $short) (i32.add (i32.shl (i64.gt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 235)))
  (func $gt_u_lmask_2 (export "gt_u_lmask_2") (type $short) (i32.add (i32.shl (i64.gt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 236)))
  (func $gt_u_lmask_3 (export "gt_u_lmask_3") (type $short) (i32.add (i32.shl (i64.gt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 237)))
  (func $gt_u_lmask_4 (export "gt_u_lmask_4") (type $short) (i32.add (i32.shl (i64.gt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 238)))
  (func $gt_u_lmask_5 (export "gt_u_lmask_5") (type $short) (i32.add (i32.shl (i64.gt_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 239)))
  (func $ge_s_lmask_0 (export "ge_s_lmask_0") (type $short) (i32.add (i32.shl (i64.ge_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 240)))
  (func $ge_s_lmask_1 (export "ge_s_lmask_1") (type $short) (i32.add (i32.shl (i64.ge_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 241)))
  (func $ge_s_lmask_2 (export "ge_s_lmask_2") (type $short) (i32.add (i32.shl (i64.ge_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 242)))
  (func $ge_s_lmask_3 (export "ge_s_lmask_3") (type $short) (i32.add (i32.shl (i64.ge_s (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 243)))
  (func $ge_s_lmask_4 (export "ge_s_lmask_4") (type $short) (i32.add (i32.shl (i64.ge_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 244)))
  (func $ge_s_lmask_5 (export "ge_s_lmask_5") (type $short) (i32.add (i32.shl (i64.ge_s (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 245)))
  (func $ge_u_lmask_0 (export "ge_u_lmask_0") (type $short) (i32.add (i32.shl (i64.ge_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 0)) (i32.const 12)) (i32.const 246)))
  (func $ge_u_lmask_1 (export "ge_u_lmask_1") (type $short) (i32.add (i32.shl (i64.ge_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1022)) (i32.const 12)) (i32.const 247)))
  (func $ge_u_lmask_2 (export "ge_u_lmask_2") (type $short) (i32.add (i32.shl (i64.ge_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1023)) (i32.const 12)) (i32.const 248)))
  (func $ge_u_lmask_3 (export "ge_u_lmask_3") (type $short) (i32.add (i32.shl (i64.ge_u (i64.and (global.get $l) (i64.const 1023)) (i64.const 1024)) (i32.const 12)) (i32.const 249)))
  (func $ge_u_lmask_4 (export "ge_u_lmask_4") (type $short) (i32.add (i32.shl (i64.ge_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -1)) (i32.const 12)) (i32.const 250)))
  (func $ge_u_lmask_5 (export "ge_u_lmask_5") (type $short) (i32.add (i32.shl (i64.ge_u (i64.and (global.get $l) (i64.const 1023)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 251)))
  (func $mlt_lmask (export "mlt_lmask") (type $short) (i32.add (i32.shl (i64.lt_u (i64.const 1023) (i64.and (global.get $l) (i64.const 1023))) (i32.const 12)) (i32.const 252)))
  (func $mge_lmask (export "mge_lmask") (type $short) (i32.add (i32.shl (i64.ge_u (i64.const 1023) (i64.and (global.get $l) (i64.const 1023))) (i32.const 12)) (i32.const 253)))
  (func $lt_s_lhalf_0 (export "lt_s_lhalf_0") (type $short) (i32.add (i32.shl (i64.lt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 254)))
  (func $lt_s_lhalf_1 (export "lt_s_lhalf_1") (type $short) (i32.add (i32.shl (i64.lt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 255)))
  (func $lt_s_lhalf_2 (export "lt_s_lhalf_2") (type $short) (i32.add (i32.shl (i64.lt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 256)))
  (func $lt_s_lhalf_3 (export "lt_s_lhalf_3") (type $short) (i32.add (i32.shl (i64.lt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 257)))
  (func $lt_s_lhalf_4 (export "lt_s_lhalf_4") (type $short) (i32.add (i32.shl (i64.lt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 258)))
  (func $lt_s_lhalf_5 (export "lt_s_lhalf_5") (type $short) (i32.add (i32.shl (i64.lt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 259)))
  (func $lt_u_lhalf_0 (export "lt_u_lhalf_0") (type $short) (i32.add (i32.shl (i64.lt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 260)))
  (func $lt_u_lhalf_1 (export "lt_u_lhalf_1") (type $short) (i32.add (i32.shl (i64.lt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 261)))
  (func $lt_u_lhalf_2 (export "lt_u_lhalf_2") (type $short) (i32.add (i32.shl (i64.lt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 262)))
  (func $lt_u_lhalf_3 (export "lt_u_lhalf_3") (type $short) (i32.add (i32.shl (i64.lt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 263)))
  (func $lt_u_lhalf_4 (export "lt_u_lhalf_4") (type $short) (i32.add (i32.shl (i64.lt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 264)))
  (func $lt_u_lhalf_5 (export "lt_u_lhalf_5") (type $short) (i32.add (i32.shl (i64.lt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 265)))
  (func $le_s_lhalf_0 (export "le_s_lhalf_0") (type $short) (i32.add (i32.shl (i64.le_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 266)))
  (func $le_s_lhalf_1 (export "le_s_lhalf_1") (type $short) (i32.add (i32.shl (i64.le_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 267)))
  (func $le_s_lhalf_2 (export "le_s_lhalf_2") (type $short) (i32.add (i32.shl (i64.le_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 268)))
  (func $le_s_lhalf_3 (export "le_s_lhalf_3") (type $short) (i32.add (i32.shl (i64.le_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 269)))
  (func $le_s_lhalf_4 (export "le_s_lhalf_4") (type $short) (i32.add (i32.shl (i64.le_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 270)))
  (func $le_s_lhalf_5 (export "le_s_lhalf_5") (type $short) (i32.add (i32.shl (i64.le_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 271)))
  (func $le_u_lhalf_0 (export "le_u_lhalf_0") (type $short) (i32.add (i32.shl (i64.le_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 272)))
  (func $le_u_lhalf_1 (export "le_u_lhalf_1") (type $short) (i32.add (i32.shl (i64.le_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 273)))
  (func $le_u_lhalf_2 (export "le_u_lhalf_2") (type $short) (i32.add (i32.shl (i64.le_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 274)))
  (func $le_u_lhalf_3 (export "le_u_lhalf_3") (type $short) (i32.add (i32.shl (i64.le_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 275)))
  (func $le_u_lhalf_4 (export "le_u_lhalf_4") (type $short) (i32.add (i32.shl (i64.le_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 276)))
  (func $le_u_lhalf_5 (export "le_u_lhalf_5") (type $short) (i32.add (i32.shl (i64.le_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 277)))
  (func $gt_s_lhalf_0 (export "gt_s_lhalf_0") (type $short) (i32.add (i32.shl (i64.gt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 278)))
  (func $gt_s_lhalf_1 (export "gt_s_lhalf_1") (type $short) (i32.add (i32.shl (i64.gt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 279)))
  (func $gt_s_lhalf_2 (export "gt_s_lhalf_2") (type $short) (i32.add (i32.shl (i64.gt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 280)))
  (func $gt_s_lhalf_3 (export "gt_s_lhalf_3") (type $short) (i32.add (i32.shl (i64.gt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 281)))
  (func $gt_s_lhalf_4 (export "gt_s_lhalf_4") (type $short) (i32.add (i32.shl (i64.gt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 282)))
  (func $gt_s_lhalf_5 (export "gt_s_lhalf_5") (type $short) (i32.add (i32.shl (i64.gt_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 283)))
  (func $gt_u_lhalf_0 (export "gt_u_lhalf_0") (type $short) (i32.add (i32.shl (i64.gt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 284)))
  (func $gt_u_lhalf_1 (export "gt_u_lhalf_1") (type $short) (i32.add (i32.shl (i64.gt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 285)))
  (func $gt_u_lhalf_2 (export "gt_u_lhalf_2") (type $short) (i32.add (i32.shl (i64.gt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 286)))
  (func $gt_u_lhalf_3 (export "gt_u_lhalf_3") (type $short) (i32.add (i32.shl (i64.gt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 287)))
  (func $gt_u_lhalf_4 (export "gt_u_lhalf_4") (type $short) (i32.add (i32.shl (i64.gt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 288)))
  (func $gt_u_lhalf_5 (export "gt_u_lhalf_5") (type $short) (i32.add (i32.shl (i64.gt_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 289)))
  (func $ge_s_lhalf_0 (export "ge_s_lhalf_0") (type $short) (i32.add (i32.shl (i64.ge_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 290)))
  (func $ge_s_lhalf_1 (export "ge_s_lhalf_1") (type $short) (i32.add (i32.shl (i64.ge_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 291)))
  (func $ge_s_lhalf_2 (export "ge_s_lhalf_2") (type $short) (i32.add (i32.shl (i64.ge_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 292)))
  (func $ge_s_lhalf_3 (export "ge_s_lhalf_3") (type $short) (i32.add (i32.shl (i64.ge_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 293)))
  (func $ge_s_lhalf_4 (export "ge_s_lhalf_4") (type $short) (i32.add (i32.shl (i64.ge_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 294)))
  (func $ge_s_lhalf_5 (export "ge_s_lhalf_5") (type $short) (i32.add (i32.shl (i64.ge_s (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 295)))
  (func $ge_u_lhalf_0 (export "ge_u_lhalf_0") (type $short) (i32.add (i32.shl (i64.ge_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 0)) (i32.const 12)) (i32.const 296)))
  (func $ge_u_lhalf_1 (export "ge_u_lhalf_1") (type $short) (i32.add (i32.shl (i64.ge_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775806)) (i32.const 12)) (i32.const 297)))
  (func $ge_u_lhalf_2 (export "ge_u_lhalf_2") (type $short) (i32.add (i32.shl (i64.ge_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const 9223372036854775807)) (i32.const 12)) (i32.const 298)))
  (func $ge_u_lhalf_3 (export "ge_u_lhalf_3") (type $short) (i32.add (i32.shl (i64.ge_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 299)))
  (func $ge_u_lhalf_4 (export "ge_u_lhalf_4") (type $short) (i32.add (i32.shl (i64.ge_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -1)) (i32.const 12)) (i32.const 300)))
  (func $ge_u_lhalf_5 (export "ge_u_lhalf_5") (type $short) (i32.add (i32.shl (i64.ge_u (i64.shr_u (global.get $l) (i64.const 1)) (i64.const -9223372036854775808)) (i32.const 12)) (i32.const 301)))
  (func $mlt_lhalf (export "mlt_lhalf") (type $short) (i32.add (i32.shl (i64.lt_u (i64.const 9223372036854775807) (i64.shr_u (global.get $l) (i64.const 1))) (i32.const 12)) (i32.const 302)))
  (func $mge_lhalf (export "mge_lhalf") (type $short) (i32.add (i32.shl (i64.ge_u (i64.const 9223372036854775807) (i64.shr_u (global.get $l) (i64.const 1))) (i32.const 12)) (i32.const 303)))
  (func $long_byte (export "long_byte") (type $long) (i64.extend_i32_s (i32.load8_u (i32.const 64))))
  (func $long_mask (export "long_mask") (type $long) (i64.extend_i32_s (i32.and (global.get $x) (i32.const 1023))))
  (func $long_half (export "long_half") (type $long) (i64.extend_i32_s (i32.shr_u (global.get $x) (i32.const 1))))
  (func $long_top (export "long_top") (type $long) (i64.extend_i32_s (i32.and (global.get $x) (i32.const -16))))
  (func $long_signed (export "long_signed") (type $long) (i64.extend_i32_s (i32.shr_s (global.get $x) (i32.const 1))))
  (func $rem_count_8 (export "rem_count_8") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_from_may_8 (export "rem_from_may_8") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (local.get $k))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_count_10 (export "rem_count_10") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (i32.const 10)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_from_may_10 (export "rem_from_may_10") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (local.get $k))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (i32.const 10)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_wraps_may (export "rem_wraps_may") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.eq (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (i32.add (local.get $i) (i32.const 3)) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 268435456)))
      (br $l)))
    (local.get $h))
  (func $rem_down (export "rem_down") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (i32.const -8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_len (export "rem_len") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_s (i32.rem_s (array.len (array.new_default $a (local.get $n))) (i32.const 4))))
  (func $rem_tested (export "rem_tested") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (if (i32.ge_s (local.get $n) (i32.const 0)) (then (return (i64.extend_i32_s (i32.rem_s (local.get $n) (i32.const 16))))))
    (i64.extend_i32_s (i32.rem_s (local.get $n) (i32.const 16))))
  (func $rem_by_byte (export "rem_by_byte") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (i32.load8_u (local.get $k))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_by_may (export "rem_by_may") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.rem_s (local.get $i) (local.get $k)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $rem_may_by_byte (export "rem_may_by_byte") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_s (i32.rem_s (local.get $n) (i32.load8_u (local.get $k)))))
  (func $rem_long (export "rem_long") (param $n i64) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (block $out (loop $l
      (br_if $out (i64.ge_s (local.get $j) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.rem_s (local.get $j) (i64.const 8))))
      (local.set $j (i64.add (local.get $j) (i64.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_count_8 (export "div_count_8") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_from_may_8 (export "div_from_may_8") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (local.get $k))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_count_10 (export "div_count_10") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (i32.const 10)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_from_may_10 (export "div_from_may_10") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (local.get $k))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (i32.const 10)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_wraps_may (export "div_wraps_may") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.eq (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (i32.add (local.get $i) (i32.const 3)) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 268435456)))
      (br $l)))
    (local.get $h))
  (func $div_down (export "div_down") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (i32.const -8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_len (export "div_len") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_s (i32.div_s (array.len (array.new_default $a (local.get $n))) (i32.const 4))))
  (func $div_tested (export "div_tested") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (if (i32.ge_s (local.get $n) (i32.const 0)) (then (return (i64.extend_i32_s (i32.div_s (local.get $n) (i32.const 16))))))
    (i64.extend_i32_s (i32.div_s (local.get $n) (i32.const 16))))
  (func $div_by_byte (export "div_by_byte") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (i32.load8_u (local.get $k))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_by_may (export "div_by_may") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (local.set $i (i32.const 0))
    (block $out (loop $l
      (br_if $out (i32.ge_s (local.get $i) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.extend_i32_s (i32.div_s (local.get $i) (local.get $k)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $div_may_by_byte (export "div_may_by_byte") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_s (i32.div_s (local.get $n) (i32.load8_u (local.get $k)))))
  (func $div_long (export "div_long") (param $n i64) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (block $out (loop $l
      (br_if $out (i64.ge_s (local.get $j) (local.get $n)))
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 31)) (i64.div_s (local.get $j) (i64.const 8))))
      (local.set $j (i64.add (local.get $j) (i64.const 1)))
      (br $l)))
    (local.get $h))
  (func $wide_byte (export "wide_byte") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_u (struct.get_u $rec $b (select (result (ref $rec)) (global.get $r1) (global.get $r2) (local.get $n)))))
  (func $wide_half (export "wide_half") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_u (struct.get_s $rec $h (select (result (ref $rec)) (global.get $r1) (global.get $r2) (local.get $n)))))
  (func $wide_word (export "wide_word") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_u (struct.get $rec $w (select (result (ref $rec)) (global.get $r1) (global.get $r2) (local.get $n)))))
  (func $wide_elem (export "wide_elem") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_u (array.get $words (select (result (ref $words)) (global.get $w1) (global.get $w2) (local.get $n)) (i32.and (local.get $k) (i32.const 1)))))
  (func $wide_part (export "wide_part") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_u (array.get_s $bytes (select (result (ref $bytes)) (global.get $b1) (global.get $b2) (local.get $n)) (i32.and (local.get $k) (i32.const 1)))))
  (func $wide_len (export "wide_len") (param $n i32) (param $k i32) (result i64) (local $i i32) (local $j i64) (local $h i64)
    (i64.extend_i32_u (array.len (select (result (ref $bytes)) (global.get $b1) (global.get $b2) (local.get $n)))))
  (func (export "all") (param $x i32) (result i64) (local $k i32) (local $h i64)
    (global.set $x (local.get $x))
    (global.set $l (i64.extend_i32_s (local.get $x)))
    (i32.store8 (i32.const 64) (local.get $x))
    (local.set $k (i32.const 0))
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 0x100000001b3)) (i64.extend_i32_u (call_indirect (type $short) (local.get $k)))))
      (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const 300))))
    (local.set $k (i32.const 300))
    (loop $l
      (local.set $h (i64.add (i64.mul (local.get $h) (i64.const 0x100000001b3)) (call_indirect (type $long) (local.get $k))))
      (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const 305))))
    (local.get $h)))
