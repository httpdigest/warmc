;; Vectorised loops over arrays (opt.c vectorize_one: v_elem_index, the guard's
;; element pointers, I_ELEM_PTR), and loops whose loads run ahead of their
;; stores, over arrays and memory (v_loads_lead).  Each function is n rounds of
;; a loop from i, up or down, over arrays of the lengths la, lb and lc, where -1
;; is no array and -2 the one before it again; it hashes what the arrays hold in
;; the end.  From test/gen_vec_arrays.py, which works out every answer.
;;
;;   copy_* inplace_* fill_* sum_* down_* signed_* sget_*
;;               each type of element: into another array, or the same one, to
;;               the last element and past it, and of no array
;;   ahead_* behind_*
;;               the element d ahead of the one written, and d behind, up and
;;               down: behind the way the loop goes it is what a round before
;;               wrote
;;   store_first load_first both_ahead ahead_and_at prefix pair_* odd_* mem_*
;;   meet* part*
;;               a load and a store of one place in one round, in either order,
;;               pairs whose places cross or meet in part, and the same of
;;               linear memory
;;   near* three two arrays or three that may be one: at the same place, and few
;;               elements apart, by a number and by the argument p
;;   beside*     two arrays read or written side by side, a pair if they were one
;;   touch_*     pairs written going down, the highest of which, or the element
;;               above them, is what the last round reads
;;   wraps* wide far too_far turn steps
;;               an index that is a sum of 32 bits, of an i64 counter, and with
;;               numbers in it that in bytes are more than 32 bits hold
;;   ways* half quad k* s*
;;               pairs, threes and fours; the k ones of arrays and rounds the
;;               module knows, with nothing left to check, the s ones leaving
;;               the loop themselves ahead of the first index past an end; both
;;               up and down, the s_base ones at an index from p
;;   if_* sel largest
;;               a store on a condition, of an array too short, or none at all,
;;               for the rounds in which nothing asks for it
;;   from_mem to_mem
;;               an array and linear memory, either of them too short
;;   top_* bottom_* ne_*
;;               the test for the end at the top, for rounds that are none too,
;;               and at the bottom
;;   rnd*        one to four stores, and loads, at random
;;   reread* around*
;;               an element read ahead of the loop, or in one around it, and
;;               again when the loop has written it, _all in rounds that make
;;               whole vectors, _once one round of them
;;   within next_to
;;               a loop that runs past the end of an array: with nothing behind
;;               it, or an array of another type that the loop writes
;;   or_none*    an array that is another or none, in bounds by the other's
;;               length, read on a condition or always
;;   moves       arrays the collector moves between one loop and the next
;;   made        an array made on the way into the loop alone, beside one that
;;               the collector moves where it is made
;;   types       one object under two array types
;;   held rows   arrays in a struct, and in an array
;;
;; stats -O2 a64: vectorised=759
;; flags: -O2 -fexact-trap
;; flags: -O2 -fno-bce
;; flags: -O3 -fno-float-reassoc -fno-fma
;; flags: WARMC_GC_FIRST_KB=64 WARMC_GC_MIN_KB=64 -O2
;;
;; run: copy_i8 0 1 90 90 0 0 => i64:-6134323214999263857
;; run: copy_i8 0 3 90 90 0 0 => i64:1670440225410911125
;; run: copy_i8 0 4 90 90 0 0 => i64:506041737436611906
;; run: copy_i8 0 15 90 90 0 0 => i64:-5028698445876032545
;; run: copy_i8 0 16 90 90 0 0 => i64:3875851100650106936
;; run: copy_i8 0 17 90 90 0 0 => i64:2707145103558986569
;; run: copy_i8 0 33 90 90 0 0 => i64:-6123709899721201332
;; run: copy_i8 0 64 90 90 0 0 => i64:-4119571921557293018
;; run: copy_i8 0 65 90 90 0 0 => i64:-2529962087216107552
;; run: copy_i8 0 90 90 90 0 0 => i64:4632198800246129863
;; run: copy_i8 0 91 90 200 0 0 => trap: out of bounds array access
;; run: copy_i8 0 91 200 90 0 0 => trap: out of bounds array access
;; run: copy_i8 0 64 90 -2 0 0 => i64:5853574822026350169
;; run: copy_i8 7 60 90 90 0 0 => i64:5072074943219707651
;; run: copy_i8 0 8 -1 90 0 0 => trap: null reference
;; run: copy_i8 0 8 90 -1 0 0 => trap: null reference
;; run: inplace_i8 0 90 90 0 0 0 => i64:7118572648623922423
;; run: inplace_i8 3 87 90 0 0 0 => i64:8411421308684647
;; run: inplace_i8 3 88 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i8 -1 5 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i8 0 7 7 0 0 0 => i64:1143823913384969265
;; run: fill_i8 0 90 90 0 0 0 => i64:-1858200347987178826
;; run: fill_i8 5 81 90 0 0 0 => i64:7197444196675320900
;; run: fill_i8 89 2 90 0 0 0 => trap: out of bounds array access
;; run: sum_i8 0 90 90 0 0 0 => i64:3198046957564560145
;; run: sum_i8 1 90 90 0 0 0 => trap: out of bounds array access
;; run: sum_i8 0 5 90 0 0 0 => i64:4492947573308135148
;; run: down_i8 89 90 90 90 0 0 => i64:2850589824457505778
;; run: down_i8 89 91 90 90 0 0 => trap: out of bounds array access
;; run: down_i8 90 5 90 90 0 0 => trap: out of bounds array access
;; run: down_i8 40 41 90 -2 0 0 => i64:7830206110997920914
;; run: down_i8 39 40 90 40 0 0 => i64:-4153193458816163495
;; run: ahead_i8_1 0 89 90 0 0 0 => i64:-1240315943279424034
;; run: ahead_i8_1 0 7 90 0 0 0 => i64:-3701005493022323483
;; run: behind_i8_1 0 89 91 0 0 0 => i64:-6195241308230826767
;; run: behind_i8_1 0 7 91 0 0 0 => i64:-3943425202853818239
;; run: ahead_i8_1_dn 80 81 90 0 0 0 => i64:8400214826340097915
;; run: ahead_i8_1_dn 80 7 90 0 0 0 => i64:-7019733238671044013
;; run: behind_i8_1_dn 80 81 91 0 0 0 => i64:-3431167749893286071
;; run: behind_i8_1_dn 80 7 91 0 0 0 => i64:2364016833840354158
;; run: ahead_i8_3 0 87 90 0 0 0 => i64:-4159939789041392507
;; run: ahead_i8_3 0 7 90 0 0 0 => i64:-3057150427825189220
;; run: behind_i8_3 0 87 93 0 0 0 => i64:-2666109901605717868
;; run: behind_i8_3 0 7 93 0 0 0 => i64:8150697250891776741
;; run: ahead_i8_3_dn 80 81 90 0 0 0 => i64:2056254040343300921
;; run: ahead_i8_3_dn 80 7 90 0 0 0 => i64:6679564330642788093
;; run: behind_i8_3_dn 80 81 93 0 0 0 => i64:-4781420832584779185
;; run: behind_i8_3_dn 80 7 93 0 0 0 => i64:4271807716065581996
;; run: ahead_i8_16 0 74 90 0 0 0 => i64:8008014567084023472
;; run: ahead_i8_16 0 7 90 0 0 0 => i64:1953612282174386017
;; run: behind_i8_16 0 74 106 0 0 0 => i64:-5651995068466444860
;; run: behind_i8_16 0 7 106 0 0 0 => i64:6503595349154609438
;; run: ahead_i8_16_dn 80 81 90 0 0 0 => trap: out of bounds array access
;; run: ahead_i8_16_dn 80 7 90 0 0 0 => trap: out of bounds array access
;; run: behind_i8_16_dn 80 81 106 0 0 0 => i64:734584774446808962
;; run: behind_i8_16_dn 80 7 106 0 0 0 => i64:9002511034637758475
;; run: ahead_i8_17 0 73 90 0 0 0 => i64:8396576958040809210
;; run: ahead_i8_17 0 7 90 0 0 0 => i64:-1644253459150136243
;; run: behind_i8_17 0 73 107 0 0 0 => i64:-5709341020073266026
;; run: behind_i8_17 0 7 107 0 0 0 => i64:-2163245109749707846
;; run: ahead_i8_17_dn 80 81 90 0 0 0 => trap: out of bounds array access
;; run: ahead_i8_17_dn 80 7 90 0 0 0 => trap: out of bounds array access
;; run: behind_i8_17_dn 80 81 107 0 0 0 => i64:-8594199777711923488
;; run: behind_i8_17_dn 80 7 107 0 0 0 => i64:-5747169334773104144
;; run: copy_i16 0 1 90 90 0 0 => i64:4831720596165296797
;; run: copy_i16 0 3 90 90 0 0 => i64:3814082730787086733
;; run: copy_i16 0 4 90 90 0 0 => i64:5986383204118758096
;; run: copy_i16 0 15 90 90 0 0 => i64:1626049482905000544
;; run: copy_i16 0 16 90 90 0 0 => i64:-7462413894839385031
;; run: copy_i16 0 17 90 90 0 0 => i64:-1542489946537629583
;; run: copy_i16 0 33 90 90 0 0 => i64:-7765308528290713510
;; run: copy_i16 0 64 90 90 0 0 => i64:-8071095433573224350
;; run: copy_i16 0 65 90 90 0 0 => i64:2397012941028322841
;; run: copy_i16 0 90 90 90 0 0 => i64:-1195172243753733927
;; run: copy_i16 0 91 90 200 0 0 => trap: out of bounds array access
;; run: copy_i16 0 91 200 90 0 0 => trap: out of bounds array access
;; run: copy_i16 0 64 90 -2 0 0 => i64:4159745089617780373
;; run: copy_i16 7 60 90 90 0 0 => i64:5622512384364294798
;; run: copy_i16 0 8 -1 90 0 0 => trap: null reference
;; run: copy_i16 0 8 90 -1 0 0 => trap: null reference
;; run: inplace_i16 0 90 90 0 0 0 => i64:-928339982091000616
;; run: inplace_i16 3 87 90 0 0 0 => i64:-1298293528016893006
;; run: inplace_i16 3 88 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i16 -1 5 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i16 0 7 7 0 0 0 => i64:-2294377689689134716
;; run: fill_i16 0 90 90 0 0 0 => i64:-1858200347987178826
;; run: fill_i16 5 81 90 0 0 0 => i64:-4079879439700628836
;; run: fill_i16 89 2 90 0 0 0 => trap: out of bounds array access
;; run: sum_i16 0 90 90 0 0 0 => i64:-3996744537430439664
;; run: sum_i16 1 90 90 0 0 0 => trap: out of bounds array access
;; run: sum_i16 0 5 90 0 0 0 => i64:-2514945590585237970
;; run: down_i16 89 90 90 90 0 0 => i64:-8564963838887233091
;; run: down_i16 89 91 90 90 0 0 => trap: out of bounds array access
;; run: down_i16 90 5 90 90 0 0 => trap: out of bounds array access
;; run: down_i16 40 41 90 -2 0 0 => i64:1236290136565827428
;; run: down_i16 39 40 90 40 0 0 => i64:-3611464799388588161
;; run: ahead_i16_1 0 89 90 0 0 0 => i64:4322762165962642757
;; run: ahead_i16_1 0 7 90 0 0 0 => i64:-3134916977580106725
;; run: behind_i16_1 0 89 91 0 0 0 => i64:-6196930158090709263
;; run: behind_i16_1 0 7 91 0 0 0 => i64:-2754789453110452763
;; run: ahead_i16_1_dn 80 81 90 0 0 0 => i64:-656354236176210850
;; run: ahead_i16_1_dn 80 7 90 0 0 0 => i64:905449677177881718
;; run: behind_i16_1_dn 80 81 91 0 0 0 => i64:-8539791201507260535
;; run: behind_i16_1_dn 80 7 91 0 0 0 => i64:-179281343731755227
;; run: ahead_i16_3 0 87 90 0 0 0 => i64:-3334428802141478923
;; run: ahead_i16_3 0 7 90 0 0 0 => i64:-7882603647405893079
;; run: behind_i16_3 0 87 93 0 0 0 => i64:7421040028648241731
;; run: behind_i16_3 0 7 93 0 0 0 => i64:7486981793031336337
;; run: ahead_i16_3_dn 80 81 90 0 0 0 => i64:-528737406571765896
;; run: ahead_i16_3_dn 80 7 90 0 0 0 => i64:451981618732494051
;; run: behind_i16_3_dn 80 81 93 0 0 0 => i64:-496710543732841580
;; run: behind_i16_3_dn 80 7 93 0 0 0 => i64:-5529769476172519861
;; run: ahead_i16_8 0 82 90 0 0 0 => i64:4411457398453586183
;; run: ahead_i16_8 0 7 90 0 0 0 => i64:589770569093204328
;; run: behind_i16_8 0 82 98 0 0 0 => i64:-3956985963495137214
;; run: behind_i16_8 0 7 98 0 0 0 => i64:1222972829171152832
;; run: ahead_i16_8_dn 80 81 90 0 0 0 => i64:-5439597349204910795
;; run: ahead_i16_8_dn 80 7 90 0 0 0 => i64:-4347916520023641766
;; run: behind_i16_8_dn 80 81 98 0 0 0 => i64:-1524155878359615662
;; run: behind_i16_8_dn 80 7 98 0 0 0 => i64:-5800237678776350758
;; run: ahead_i16_9 0 81 90 0 0 0 => i64:-4068447341423794025
;; run: ahead_i16_9 0 7 90 0 0 0 => i64:7439383995650835692
;; run: behind_i16_9 0 81 99 0 0 0 => i64:8940795957352893390
;; run: behind_i16_9 0 7 99 0 0 0 => i64:6320424612478324188
;; run: ahead_i16_9_dn 80 81 90 0 0 0 => i64:8729068938335807572
;; run: ahead_i16_9_dn 80 7 90 0 0 0 => i64:-8195870518312559684
;; run: behind_i16_9_dn 80 81 99 0 0 0 => i64:2774216916946245292
;; run: behind_i16_9_dn 80 7 99 0 0 0 => i64:-5735469529143097949
;; run: copy_i32 0 1 90 90 0 0 => i64:5136288707080004120
;; run: copy_i32 0 3 90 90 0 0 => i64:-5020290236650455445
;; run: copy_i32 0 4 90 90 0 0 => i64:2777629221995649447
;; run: copy_i32 0 15 90 90 0 0 => i64:3925616324417027782
;; run: copy_i32 0 16 90 90 0 0 => i64:-736645395958292318
;; run: copy_i32 0 17 90 90 0 0 => i64:1281325623692654297
;; run: copy_i32 0 33 90 90 0 0 => i64:-6331942909601920148
;; run: copy_i32 0 64 90 90 0 0 => i64:-5108053870009478610
;; run: copy_i32 0 65 90 90 0 0 => i64:3147115276620746926
;; run: copy_i32 0 90 90 90 0 0 => i64:-4491222599863024840
;; run: copy_i32 0 91 90 200 0 0 => trap: out of bounds array access
;; run: copy_i32 0 91 200 90 0 0 => trap: out of bounds array access
;; run: copy_i32 0 64 90 -2 0 0 => i64:5660044503614454239
;; run: copy_i32 7 60 90 90 0 0 => i64:-9160091508667892665
;; run: copy_i32 0 8 -1 90 0 0 => trap: null reference
;; run: copy_i32 0 8 90 -1 0 0 => trap: null reference
;; run: inplace_i32 0 90 90 0 0 0 => i64:-6792772009520937566
;; run: inplace_i32 3 87 90 0 0 0 => i64:-3879392954983045329
;; run: inplace_i32 3 88 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i32 -1 5 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i32 0 7 7 0 0 0 => i64:3483410461631083399
;; run: fill_i32 0 90 90 0 0 0 => i64:-1858200347987178826
;; run: fill_i32 5 81 90 0 0 0 => i64:7147432625221218036
;; run: fill_i32 89 2 90 0 0 0 => trap: out of bounds array access
;; run: sum_i32 0 90 90 0 0 0 => i64:6086823689634197727
;; run: sum_i32 1 90 90 0 0 0 => trap: out of bounds array access
;; run: sum_i32 0 5 90 0 0 0 => i64:-1032332892051207284
;; run: down_i32 89 90 90 90 0 0 => i64:-681126988774182565
;; run: down_i32 89 91 90 90 0 0 => trap: out of bounds array access
;; run: down_i32 90 5 90 90 0 0 => trap: out of bounds array access
;; run: down_i32 40 41 90 -2 0 0 => i64:-2830811451644726505
;; run: down_i32 39 40 90 40 0 0 => i64:-5477176631152100939
;; run: ahead_i32_1 0 89 90 0 0 0 => i64:-6703778130734966992
;; run: ahead_i32_1 0 7 90 0 0 0 => i64:-1675833174948076095
;; run: behind_i32_1 0 89 91 0 0 0 => i64:-7546217365109116228
;; run: behind_i32_1 0 7 91 0 0 0 => i64:3196839990959393229
;; run: ahead_i32_1_dn 80 81 90 0 0 0 => i64:1670245713313271440
;; run: ahead_i32_1_dn 80 7 90 0 0 0 => i64:9149770043527573743
;; run: behind_i32_1_dn 80 81 91 0 0 0 => i64:259410527684159426
;; run: behind_i32_1_dn 80 7 91 0 0 0 => i64:-8312160888765736364
;; run: ahead_i32_3 0 87 90 0 0 0 => i64:467739614045540644
;; run: ahead_i32_3 0 7 90 0 0 0 => i64:-7017787518191931200
;; run: behind_i32_3 0 87 93 0 0 0 => i64:1663581870486765192
;; run: behind_i32_3 0 7 93 0 0 0 => i64:-2148757346858205604
;; run: ahead_i32_3_dn 80 81 90 0 0 0 => i64:7279430276885547549
;; run: ahead_i32_3_dn 80 7 90 0 0 0 => i64:-8997029576941263803
;; run: behind_i32_3_dn 80 81 93 0 0 0 => i64:-3218052328648631902
;; run: behind_i32_3_dn 80 7 93 0 0 0 => i64:3117436715539463975
;; run: ahead_i32_4 0 86 90 0 0 0 => i64:4274384033007632095
;; run: ahead_i32_4 0 7 90 0 0 0 => i64:-5140677383028257087
;; run: behind_i32_4 0 86 94 0 0 0 => i64:-5783549607115216971
;; run: behind_i32_4 0 7 94 0 0 0 => i64:5306071605828995472
;; run: ahead_i32_4_dn 80 81 90 0 0 0 => i64:-8330371602421779392
;; run: ahead_i32_4_dn 80 7 90 0 0 0 => i64:-3883891425280098420
;; run: behind_i32_4_dn 80 81 94 0 0 0 => i64:5593294938760594887
;; run: behind_i32_4_dn 80 7 94 0 0 0 => i64:4234108725599742086
;; run: ahead_i32_5 0 85 90 0 0 0 => i64:6177270495876178223
;; run: ahead_i32_5 0 7 90 0 0 0 => i64:9148675759754196849
;; run: behind_i32_5 0 85 95 0 0 0 => i64:3614281226796283380
;; run: behind_i32_5 0 7 95 0 0 0 => i64:1254581177124414066
;; run: ahead_i32_5_dn 80 81 90 0 0 0 => i64:-7180679665334403088
;; run: ahead_i32_5_dn 80 7 90 0 0 0 => i64:-1541135630087170235
;; run: behind_i32_5_dn 80 81 95 0 0 0 => i64:-4974416895856303784
;; run: behind_i32_5_dn 80 7 95 0 0 0 => i64:6512760249743576250
;; run: copy_i64 0 1 90 90 0 0 => i64:-358351693711064800
;; run: copy_i64 0 3 90 90 0 0 => i64:-4714726194499731885
;; run: copy_i64 0 4 90 90 0 0 => i64:8094102208589594233
;; run: copy_i64 0 15 90 90 0 0 => i64:2909328075336895155
;; run: copy_i64 0 16 90 90 0 0 => i64:8367704441002500567
;; run: copy_i64 0 17 90 90 0 0 => i64:7731770472574969872
;; run: copy_i64 0 33 90 90 0 0 => i64:1058096445996918674
;; run: copy_i64 0 64 90 90 0 0 => i64:-8913604684737988229
;; run: copy_i64 0 65 90 90 0 0 => i64:-8039718935063074600
;; run: copy_i64 0 90 90 90 0 0 => i64:3402656615617481745
;; run: copy_i64 0 91 90 200 0 0 => trap: out of bounds array access
;; run: copy_i64 0 91 200 90 0 0 => trap: out of bounds array access
;; run: copy_i64 0 64 90 -2 0 0 => i64:6114467396861388983
;; run: copy_i64 7 60 90 90 0 0 => i64:1141245486298870303
;; run: copy_i64 0 8 -1 90 0 0 => trap: null reference
;; run: copy_i64 0 8 90 -1 0 0 => trap: null reference
;; run: inplace_i64 0 90 90 0 0 0 => i64:797422500231401227
;; run: inplace_i64 3 87 90 0 0 0 => i64:1121839545240314241
;; run: inplace_i64 3 88 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i64 -1 5 90 0 0 0 => trap: out of bounds array access
;; run: inplace_i64 0 7 7 0 0 0 => i64:2049278041762294425
;; run: fill_i64 0 90 90 0 0 0 => i64:-1858200347987178826
;; run: fill_i64 5 81 90 0 0 0 => i64:-8701778398954581113
;; run: fill_i64 89 2 90 0 0 0 => trap: out of bounds array access
;; run: sum_i64 0 90 90 0 0 0 => i64:-2417466401674804012
;; run: sum_i64 1 90 90 0 0 0 => trap: out of bounds array access
;; run: sum_i64 0 5 90 0 0 0 => i64:2911333647369250144
;; run: down_i64 89 90 90 90 0 0 => i64:2371951158414231172
;; run: down_i64 89 91 90 90 0 0 => trap: out of bounds array access
;; run: down_i64 90 5 90 90 0 0 => trap: out of bounds array access
;; run: down_i64 40 41 90 -2 0 0 => i64:-1859481010453604273
;; run: down_i64 39 40 90 40 0 0 => i64:-582588100554772107
;; run: ahead_i64_1 0 89 90 0 0 0 => i64:3860704185789056386
;; run: ahead_i64_1 0 7 90 0 0 0 => i64:-1436919399866289921
;; run: behind_i64_1 0 89 91 0 0 0 => i64:7299370939406626843
;; run: behind_i64_1 0 7 91 0 0 0 => i64:2814176257883813724
;; run: ahead_i64_1_dn 80 81 90 0 0 0 => i64:7838164792794528762
;; run: ahead_i64_1_dn 80 7 90 0 0 0 => i64:3612483264700429730
;; run: behind_i64_1_dn 80 81 91 0 0 0 => i64:-5767220373168427431
;; run: behind_i64_1_dn 80 7 91 0 0 0 => i64:-6356194727222079332
;; run: ahead_i64_2 0 88 90 0 0 0 => i64:-6400578520945945264
;; run: ahead_i64_2 0 7 90 0 0 0 => i64:6463650999422444287
;; run: behind_i64_2 0 88 92 0 0 0 => i64:-2148944991366497313
;; run: behind_i64_2 0 7 92 0 0 0 => i64:-3791473677343084525
;; run: ahead_i64_2_dn 80 81 90 0 0 0 => i64:-6691375920283488423
;; run: ahead_i64_2_dn 80 7 90 0 0 0 => i64:7915895990123323238
;; run: behind_i64_2_dn 80 81 92 0 0 0 => i64:5163386699128333278
;; run: behind_i64_2_dn 80 7 92 0 0 0 => i64:-8007371344677124846
;; run: ahead_i64_3 0 87 90 0 0 0 => i64:-8293515160244057266
;; run: ahead_i64_3 0 7 90 0 0 0 => i64:4199865374554552506
;; run: behind_i64_3 0 87 93 0 0 0 => i64:402755210215476290
;; run: behind_i64_3 0 7 93 0 0 0 => i64:-8806921922874817419
;; run: ahead_i64_3_dn 80 81 90 0 0 0 => i64:4151621984059026575
;; run: ahead_i64_3_dn 80 7 90 0 0 0 => i64:6919017021287321223
;; run: behind_i64_3_dn 80 81 93 0 0 0 => i64:-4515844647374840319
;; run: behind_i64_3_dn 80 7 93 0 0 0 => i64:-441558718719658387
;; run: copy_f32 0 1 90 90 0 0 => i64:5609976789852545016
;; run: copy_f32 0 3 90 90 0 0 => i64:7210711707692396936
;; run: copy_f32 0 4 90 90 0 0 => i64:4096488998022322371
;; run: copy_f32 0 15 90 90 0 0 => i64:-7702002278341577876
;; run: copy_f32 0 16 90 90 0 0 => i64:2760608206340526850
;; run: copy_f32 0 17 90 90 0 0 => i64:6196650760081719967
;; run: copy_f32 0 33 90 90 0 0 => i64:-7719493472721584112
;; run: copy_f32 0 64 90 90 0 0 => i64:7555964102516995930
;; run: copy_f32 0 65 90 90 0 0 => i64:9061006960937519361
;; run: copy_f32 0 90 90 90 0 0 => i64:1041982697183771893
;; run: copy_f32 0 91 90 200 0 0 => trap: out of bounds array access
;; run: copy_f32 0 91 200 90 0 0 => trap: out of bounds array access
;; run: copy_f32 0 64 90 -2 0 0 => i64:-3811594923612998456
;; run: copy_f32 7 60 90 90 0 0 => i64:-1982661192670715518
;; run: copy_f32 0 8 -1 90 0 0 => trap: null reference
;; run: copy_f32 0 8 90 -1 0 0 => trap: null reference
;; run: inplace_f32 0 90 90 0 0 0 => i64:9061471884355690481
;; run: inplace_f32 3 87 90 0 0 0 => i64:-9037802310247127544
;; run: inplace_f32 3 88 90 0 0 0 => trap: out of bounds array access
;; run: inplace_f32 -1 5 90 0 0 0 => trap: out of bounds array access
;; run: inplace_f32 0 7 7 0 0 0 => i64:6122509347321724378
;; run: fill_f32 0 90 90 0 0 0 => i64:-6758516743143203268
;; run: fill_f32 5 81 90 0 0 0 => i64:4183417620927638170
;; run: fill_f32 89 2 90 0 0 0 => trap: out of bounds array access
;; run: sum_f32 0 90 90 0 0 0 => i64:4824493257544521686
;; run: sum_f32 1 90 90 0 0 0 => trap: out of bounds array access
;; run: sum_f32 0 5 90 0 0 0 => i64:-5182983488213640647
;; run: down_f32 89 90 90 90 0 0 => i64:-6543051545957819059
;; run: down_f32 89 91 90 90 0 0 => trap: out of bounds array access
;; run: down_f32 90 5 90 90 0 0 => trap: out of bounds array access
;; run: down_f32 40 41 90 -2 0 0 => i64:4043109533194209821
;; run: down_f32 39 40 90 40 0 0 => i64:-7420073387379199557
;; run: ahead_f32_1 0 89 90 0 0 0 => i64:7576786771264242825
;; run: ahead_f32_1 0 7 90 0 0 0 => i64:4094715374611613582
;; run: behind_f32_1 0 89 91 0 0 0 => i64:-4899718050450213248
;; run: behind_f32_1 0 7 91 0 0 0 => i64:-749183153829314093
;; run: ahead_f32_1_dn 80 81 90 0 0 0 => i64:-6045631803241635473
;; run: ahead_f32_1_dn 80 7 90 0 0 0 => i64:-5970117997199923507
;; run: behind_f32_1_dn 80 81 91 0 0 0 => i64:-7141320342908445258
;; run: behind_f32_1_dn 80 7 91 0 0 0 => i64:702764181202881209
;; run: ahead_f32_3 0 87 90 0 0 0 => i64:-5934459390992959709
;; run: ahead_f32_3 0 7 90 0 0 0 => i64:-8702568823263983479
;; run: behind_f32_3 0 87 93 0 0 0 => i64:6198634147397385931
;; run: behind_f32_3 0 7 93 0 0 0 => i64:-4353155116845889364
;; run: ahead_f32_3_dn 80 81 90 0 0 0 => i64:1572991860096707361
;; run: ahead_f32_3_dn 80 7 90 0 0 0 => i64:6960415384784568181
;; run: behind_f32_3_dn 80 81 93 0 0 0 => i64:4275755781681551714
;; run: behind_f32_3_dn 80 7 93 0 0 0 => i64:-8256421720237610011
;; run: ahead_f32_4 0 86 90 0 0 0 => i64:-1668572528094760029
;; run: ahead_f32_4 0 7 90 0 0 0 => i64:-8259157637990370659
;; run: behind_f32_4 0 86 94 0 0 0 => i64:518394360646794788
;; run: behind_f32_4 0 7 94 0 0 0 => i64:-2747858071421474420
;; run: ahead_f32_4_dn 80 81 90 0 0 0 => i64:6372182303519292586
;; run: ahead_f32_4_dn 80 7 90 0 0 0 => i64:-5150086012275164179
;; run: behind_f32_4_dn 80 81 94 0 0 0 => i64:3344672832423210522
;; run: behind_f32_4_dn 80 7 94 0 0 0 => i64:-895789921729510832
;; run: ahead_f32_5 0 85 90 0 0 0 => i64:-3793365527354167820
;; run: ahead_f32_5 0 7 90 0 0 0 => i64:-3618224824372064243
;; run: behind_f32_5 0 85 95 0 0 0 => i64:1611289889036871828
;; run: behind_f32_5 0 7 95 0 0 0 => i64:5013240351673826779
;; run: ahead_f32_5_dn 80 81 90 0 0 0 => i64:-833016382767839478
;; run: ahead_f32_5_dn 80 7 90 0 0 0 => i64:2924195750910697176
;; run: behind_f32_5_dn 80 81 95 0 0 0 => i64:-6136019557776341347
;; run: behind_f32_5_dn 80 7 95 0 0 0 => i64:153638062074476957
;; run: copy_f64 0 1 90 90 0 0 => i64:4231072079997589028
;; run: copy_f64 0 3 90 90 0 0 => i64:-3974111937153140063
;; run: copy_f64 0 4 90 90 0 0 => i64:4314399543119861252
;; run: copy_f64 0 15 90 90 0 0 => i64:-727042789909945071
;; run: copy_f64 0 16 90 90 0 0 => i64:6606264919652291069
;; run: copy_f64 0 17 90 90 0 0 => i64:7648683426216356867
;; run: copy_f64 0 33 90 90 0 0 => i64:-2797981721649247178
;; run: copy_f64 0 64 90 90 0 0 => i64:-8519470771138335484
;; run: copy_f64 0 65 90 90 0 0 => i64:2087031624407339052
;; run: copy_f64 0 90 90 90 0 0 => i64:2919971658086038783
;; run: copy_f64 0 91 90 200 0 0 => trap: out of bounds array access
;; run: copy_f64 0 91 200 90 0 0 => trap: out of bounds array access
;; run: copy_f64 0 64 90 -2 0 0 => i64:5884938197143191371
;; run: copy_f64 7 60 90 90 0 0 => i64:8698858014789440603
;; run: copy_f64 0 8 -1 90 0 0 => trap: null reference
;; run: copy_f64 0 8 90 -1 0 0 => trap: null reference
;; run: inplace_f64 0 90 90 0 0 0 => i64:6766849934696019525
;; run: inplace_f64 3 87 90 0 0 0 => i64:1299555251010288160
;; run: inplace_f64 3 88 90 0 0 0 => trap: out of bounds array access
;; run: inplace_f64 -1 5 90 0 0 0 => trap: out of bounds array access
;; run: inplace_f64 0 7 7 0 0 0 => i64:7946734995432961954
;; run: fill_f64 0 90 90 0 0 0 => i64:-1524278916266224585
;; run: fill_f64 5 81 90 0 0 0 => i64:-8790206092437126155
;; run: fill_f64 89 2 90 0 0 0 => trap: out of bounds array access
;; run: sum_f64 0 90 90 0 0 0 => i64:-7561854929636031169
;; run: sum_f64 1 90 90 0 0 0 => trap: out of bounds array access
;; run: sum_f64 0 5 90 0 0 0 => i64:-8845118596585148156
;; run: down_f64 89 90 90 90 0 0 => i64:-7185726002602903235
;; run: down_f64 89 91 90 90 0 0 => trap: out of bounds array access
;; run: down_f64 90 5 90 90 0 0 => trap: out of bounds array access
;; run: down_f64 40 41 90 -2 0 0 => i64:-3061030078091064262
;; run: down_f64 39 40 90 40 0 0 => i64:-9182149075082338448
;; run: ahead_f64_1 0 89 90 0 0 0 => i64:-578424034343469750
;; run: ahead_f64_1 0 7 90 0 0 0 => i64:757389397632771041
;; run: behind_f64_1 0 89 91 0 0 0 => i64:8356615758909531125
;; run: behind_f64_1 0 7 91 0 0 0 => i64:287284785069806174
;; run: ahead_f64_1_dn 80 81 90 0 0 0 => i64:5707558588985131412
;; run: ahead_f64_1_dn 80 7 90 0 0 0 => i64:-6915708173207751200
;; run: behind_f64_1_dn 80 81 91 0 0 0 => i64:5829512081394766605
;; run: behind_f64_1_dn 80 7 91 0 0 0 => i64:-156390920506004296
;; run: ahead_f64_2 0 88 90 0 0 0 => i64:7482555180623971456
;; run: ahead_f64_2 0 7 90 0 0 0 => i64:4808141955774529628
;; run: behind_f64_2 0 88 92 0 0 0 => i64:-2420707312336650613
;; run: behind_f64_2 0 7 92 0 0 0 => i64:-8243865939425876817
;; run: ahead_f64_2_dn 80 81 90 0 0 0 => i64:516207366863519611
;; run: ahead_f64_2_dn 80 7 90 0 0 0 => i64:-6821884118179109142
;; run: behind_f64_2_dn 80 81 92 0 0 0 => i64:9111757033310768954
;; run: behind_f64_2_dn 80 7 92 0 0 0 => i64:2244515895800830046
;; run: ahead_f64_3 0 87 90 0 0 0 => i64:-3520212873646524640
;; run: ahead_f64_3 0 7 90 0 0 0 => i64:839849930167792836
;; run: behind_f64_3 0 87 93 0 0 0 => i64:5853894433186898223
;; run: behind_f64_3 0 7 93 0 0 0 => i64:8487993223923001659
;; run: ahead_f64_3_dn 80 81 90 0 0 0 => i64:-6679893756099192481
;; run: ahead_f64_3_dn 80 7 90 0 0 0 => i64:2609300205538714284
;; run: behind_f64_3_dn 80 81 93 0 0 0 => i64:-625743743241556474
;; run: behind_f64_3_dn 80 7 93 0 0 0 => i64:4799921321783538517
;; run: signed_i8 0 90 90 0 0 0 => i64:5091906668204996577
;; run: signed_i8 2 80 90 0 0 0 => i64:-4769342404801840010
;; run: sget_i8 0 90 90 90 0 0 => i64:2814040677429461006
;; run: sget_i8 0 90 90 -2 0 0 => i64:-3258233164655975366
;; run: signed_i16 0 90 90 0 0 0 => i64:-8668252128791374410
;; run: signed_i16 2 80 90 0 0 0 => i64:2412254928277605519
;; run: sget_i16 0 90 90 90 0 0 => i64:4581885122417891499
;; run: sget_i16 0 90 90 -2 0 0 => i64:-1765865701740051414
;; run: meet_i32 0 4 90 -2 0 0 => i64:-5562356199603186572
;; run: meet_i32 0 4 90 90 0 0 => i64:-6411367789592047259
;; run: meet_i32 0 5 90 -2 0 0 => i64:-2317938593345515421
;; run: meet_i32 0 5 90 90 0 0 => i64:-3180105477687668298
;; run: meet_i32 0 16 90 -2 0 0 => i64:2877295273193840082
;; run: meet_i32 0 16 90 90 0 0 => i64:-7070155208757031672
;; run: part_i32 0 4 90 -2 0 0 => i64:-5421198764323856025
;; run: part_i32 0 4 90 90 0 0 => i64:-3179483097299756471
;; run: part_i32 0 5 90 -2 0 0 => i64:-8941788307038678566
;; run: part_i32 0 5 90 90 0 0 => i64:343849650268417768
;; run: part_i32 0 16 90 -2 0 0 => i64:8799780700932551190
;; run: part_i32 0 16 90 90 0 0 => i64:-4375016219188713835
;; run: meets_i32 0 4 90 -2 0 0 => i64:2960235505882876362
;; run: meets_i32 0 4 90 90 0 0 => i64:7648174613694071996
;; run: meets_i32 0 5 90 -2 0 0 => i64:9074631698970115920
;; run: meets_i32 0 5 90 90 0 0 => i64:-6322862848260654238
;; run: meets_i32 0 16 90 -2 0 0 => i64:5087028115854935765
;; run: meets_i32 0 16 90 90 0 0 => i64:6808110116259234571
;; run: parts_i32 0 4 90 -2 0 0 => i64:2505211785612754868
;; run: parts_i32 0 4 90 90 0 0 => i64:-7557073188255718063
;; run: parts_i32 0 5 90 -2 0 0 => i64:3532970151819026910
;; run: parts_i32 0 5 90 90 0 0 => i64:236474260347335646
;; run: parts_i32 0 16 90 -2 0 0 => i64:1815960444838260788
;; run: parts_i32 0 16 90 90 0 0 => i64:-2194608049859027590
;; run: meet_i32_dn 3 4 90 -2 0 0 => i64:-3607898098129779132
;; run: meet_i32_dn 3 4 90 90 0 0 => i64:3174661664118978724
;; run: meet_i32_dn 4 5 90 -2 0 0 => i64:2846453630057376916
;; run: meet_i32_dn 4 5 90 90 0 0 => i64:3570176387927248108
;; run: meet_i32_dn 15 16 90 -2 0 0 => i64:-2270917080674269328
;; run: meet_i32_dn 15 16 90 90 0 0 => i64:6205761861866444260
;; run: part_i32_dn 3 4 90 -2 0 0 => i64:-8283038332433110608
;; run: part_i32_dn 3 4 90 90 0 0 => i64:4316094143950091143
;; run: part_i32_dn 4 5 90 -2 0 0 => i64:4839581851358403959
;; run: part_i32_dn 4 5 90 90 0 0 => i64:-3643939448484090767
;; run: part_i32_dn 15 16 90 -2 0 0 => i64:7246141580938467562
;; run: part_i32_dn 15 16 90 90 0 0 => i64:-6559861749826477882
;; run: meets_i32_dn 3 4 90 -2 0 0 => i64:-3993064565627021816
;; run: meets_i32_dn 3 4 90 90 0 0 => i64:6740907250130888721
;; run: meets_i32_dn 4 5 90 -2 0 0 => i64:5085319147604161909
;; run: meets_i32_dn 4 5 90 90 0 0 => i64:-6239862111913059057
;; run: meets_i32_dn 15 16 90 -2 0 0 => i64:8484754666935193129
;; run: meets_i32_dn 15 16 90 90 0 0 => i64:5011828422239396651
;; run: parts_i32_dn 3 4 90 -2 0 0 => i64:-8773373440173214885
;; run: parts_i32_dn 3 4 90 90 0 0 => i64:-5305277633705846224
;; run: parts_i32_dn 4 5 90 -2 0 0 => i64:-1169550794280534444
;; run: parts_i32_dn 4 5 90 90 0 0 => i64:7979797536922850716
;; run: parts_i32_dn 15 16 90 -2 0 0 => i64:-5167984818670383527
;; run: parts_i32_dn 15 16 90 90 0 0 => i64:-8131833226056001345
;; run: meet_f64 0 2 90 -2 0 0 => i64:3081690957148344797
;; run: meet_f64 0 2 90 90 0 0 => i64:5394740311054432254
;; run: meet_f64 0 3 90 -2 0 0 => i64:-3712951699939079859
;; run: meet_f64 0 3 90 90 0 0 => i64:4230086847399844951
;; run: meet_f64 0 8 90 -2 0 0 => i64:283257525265944297
;; run: meet_f64 0 8 90 90 0 0 => i64:-4017453324986615163
;; run: part_f64 0 2 90 -2 0 0 => i64:-8414427070407199958
;; run: part_f64 0 2 90 90 0 0 => i64:-4507226046016899663
;; run: part_f64 0 3 90 -2 0 0 => i64:-6210096603855895329
;; run: part_f64 0 3 90 90 0 0 => i64:-3792598255570398253
;; run: part_f64 0 8 90 -2 0 0 => i64:8088188248053505039
;; run: part_f64 0 8 90 90 0 0 => i64:5444539837203094177
;; run: meets_f64 0 2 90 -2 0 0 => i64:-5078803273579549916
;; run: meets_f64 0 2 90 90 0 0 => i64:-3963276232062699525
;; run: meets_f64 0 3 90 -2 0 0 => i64:4487469675954937252
;; run: meets_f64 0 3 90 90 0 0 => i64:-12073629391502847
;; run: meets_f64 0 8 90 -2 0 0 => i64:-345366164339976985
;; run: meets_f64 0 8 90 90 0 0 => i64:6899246836518926860
;; run: parts_f64 0 2 90 -2 0 0 => i64:8293306125800887608
;; run: parts_f64 0 2 90 90 0 0 => i64:-1976555474085382087
;; run: parts_f64 0 3 90 -2 0 0 => i64:30871747821806494
;; run: parts_f64 0 3 90 90 0 0 => i64:1218697625226899869
;; run: parts_f64 0 8 90 -2 0 0 => i64:-2436471027082300002
;; run: parts_f64 0 8 90 90 0 0 => i64:-5895105668670866184
;; run: meet_f64_dn 1 2 90 -2 0 0 => i64:1611306778400851245
;; run: meet_f64_dn 1 2 90 90 0 0 => i64:8066903938631282686
;; run: meet_f64_dn 2 3 90 -2 0 0 => i64:-7372487895365945926
;; run: meet_f64_dn 2 3 90 90 0 0 => i64:8524371799238669817
;; run: meet_f64_dn 7 8 90 -2 0 0 => i64:4442115095322230200
;; run: meet_f64_dn 7 8 90 90 0 0 => i64:8971790518256613312
;; run: part_f64_dn 1 2 90 -2 0 0 => i64:-3472806015651633543
;; run: part_f64_dn 1 2 90 90 0 0 => i64:4743440247621218224
;; run: part_f64_dn 2 3 90 -2 0 0 => i64:4291654347573422098
;; run: part_f64_dn 2 3 90 90 0 0 => i64:-308102940520966177
;; run: part_f64_dn 7 8 90 -2 0 0 => i64:-6375452764993958724
;; run: part_f64_dn 7 8 90 90 0 0 => i64:-5103893114970146692
;; run: meets_f64_dn 1 2 90 -2 0 0 => i64:-7252633874338751341
;; run: meets_f64_dn 1 2 90 90 0 0 => i64:8904957666195395945
;; run: meets_f64_dn 2 3 90 -2 0 0 => i64:-130973292352732775
;; run: meets_f64_dn 2 3 90 90 0 0 => i64:7999875957352151036
;; run: meets_f64_dn 7 8 90 -2 0 0 => i64:676632885409294472
;; run: meets_f64_dn 7 8 90 90 0 0 => i64:-1864409832146479626
;; run: parts_f64_dn 1 2 90 -2 0 0 => i64:8205885906778126324
;; run: parts_f64_dn 1 2 90 90 0 0 => i64:-3798748382472158464
;; run: parts_f64_dn 2 3 90 -2 0 0 => i64:-7621741076433361095
;; run: parts_f64_dn 2 3 90 90 0 0 => i64:-1993883711813155512
;; run: parts_f64_dn 7 8 90 -2 0 0 => i64:3318466780351173195
;; run: parts_f64_dn 7 8 90 90 0 0 => i64:-1470629311057809367
;; run: meet_i8 0 16 90 -2 0 0 => i64:-4070448774486029409
;; run: meet_i8 0 16 90 90 0 0 => i64:5503801783120318358
;; run: meet_i8 0 17 90 -2 0 0 => i64:-7695084833078440244
;; run: meet_i8 0 17 90 90 0 0 => i64:6465660182429164912
;; run: meet_i8 0 64 90 -2 0 0 => i64:-7186717395297756687
;; run: meet_i8 0 64 90 90 0 0 => i64:6744510934174634011
;; run: part_i8 0 16 90 -2 0 0 => i64:-8693888430436788106
;; run: part_i8 0 16 90 90 0 0 => i64:1386746997361537183
;; run: part_i8 0 17 90 -2 0 0 => i64:9183654275066257726
;; run: part_i8 0 17 90 90 0 0 => i64:-2636340493557664680
;; run: part_i8 0 64 90 -2 0 0 => i64:1629461306251324778
;; run: part_i8 0 64 90 90 0 0 => i64:2248345509743414790
;; run: meets_i8 0 16 90 -2 0 0 => i64:7439774535492922582
;; run: meets_i8 0 16 90 90 0 0 => i64:4299798044946124169
;; run: meets_i8 0 17 90 -2 0 0 => i64:2479505214536186016
;; run: meets_i8 0 17 90 90 0 0 => i64:6436309663899878121
;; run: meets_i8 0 64 90 -2 0 0 => i64:799083022942624675
;; run: meets_i8 0 64 90 90 0 0 => i64:8656935570057168058
;; run: parts_i8 0 16 90 -2 0 0 => i64:1205588201187426301
;; run: parts_i8 0 16 90 90 0 0 => i64:-9009855587120840423
;; run: parts_i8 0 17 90 -2 0 0 => i64:-4507117242464452444
;; run: parts_i8 0 17 90 90 0 0 => i64:-5342362394807890834
;; run: parts_i8 0 64 90 -2 0 0 => i64:-7706005533973925032
;; run: parts_i8 0 64 90 90 0 0 => i64:6133851262844679786
;; run: meet_i8_dn 15 16 90 -2 0 0 => i64:-609418042840547864
;; run: meet_i8_dn 15 16 90 90 0 0 => i64:5264756240497948279
;; run: meet_i8_dn 16 17 90 -2 0 0 => i64:-1577718566296295548
;; run: meet_i8_dn 16 17 90 90 0 0 => i64:-915265604028406139
;; run: meet_i8_dn 63 64 90 -2 0 0 => i64:-6179463600688431338
;; run: meet_i8_dn 63 64 90 90 0 0 => i64:147858891840766633
;; run: part_i8_dn 15 16 90 -2 0 0 => i64:8400652535589869688
;; run: part_i8_dn 15 16 90 90 0 0 => i64:8487217062456903002
;; run: part_i8_dn 16 17 90 -2 0 0 => i64:-5800100284494684802
;; run: part_i8_dn 16 17 90 90 0 0 => i64:-8017168391419525406
;; run: part_i8_dn 63 64 90 -2 0 0 => i64:8624172071320052556
;; run: part_i8_dn 63 64 90 90 0 0 => i64:-5718708935898918564
;; run: meets_i8_dn 15 16 90 -2 0 0 => i64:6714030828253085325
;; run: meets_i8_dn 15 16 90 90 0 0 => i64:-2176640222656280320
;; run: meets_i8_dn 16 17 90 -2 0 0 => i64:7771878939338501713
;; run: meets_i8_dn 16 17 90 90 0 0 => i64:-3328750945806697105
;; run: meets_i8_dn 63 64 90 -2 0 0 => i64:5579334898353348492
;; run: meets_i8_dn 63 64 90 90 0 0 => i64:-8647185342202105509
;; run: parts_i8_dn 15 16 90 -2 0 0 => i64:-4077765989303172297
;; run: parts_i8_dn 15 16 90 90 0 0 => i64:-3198649923850164589
;; run: parts_i8_dn 16 17 90 -2 0 0 => i64:6326676142962412942
;; run: parts_i8_dn 16 17 90 90 0 0 => i64:-7851571884222445332
;; run: parts_i8_dn 63 64 90 -2 0 0 => i64:9183973604139827681
;; run: parts_i8_dn 63 64 90 90 0 0 => i64:4204242401532981057
;; run: store_first 0 80 90 0 0 0 => i64:1544166342605293042
;; run: store_first 0 9 90 0 0 0 => i64:-4394329145742878213
;; run: store_first 0 90 90 0 0 0 => trap: out of bounds array access
;; run: load_first 0 80 90 0 0 0 => i64:-5120828763738921052
;; run: load_first 0 9 90 0 0 0 => i64:195295451350241125
;; run: load_first 0 90 90 0 0 0 => trap: out of bounds array access
;; run: both_ahead 0 80 90 0 0 0 => i64:-3761105507370771936
;; run: both_ahead 0 9 90 0 0 0 => i64:399556311167325947
;; run: both_ahead 0 90 90 0 0 0 => trap: out of bounds array access
;; run: ahead_and_at 0 80 90 0 0 0 => i64:9004229981459053527
;; run: ahead_and_at 0 9 90 0 0 0 => i64:8329123180443778299
;; run: ahead_and_at 0 90 90 0 0 0 => trap: out of bounds array access
;; run: prefix 0 80 90 0 0 0 => i64:-5762576027332093993
;; run: prefix 0 9 90 0 0 0 => i64:9010488178214825886
;; run: prefix 0 90 90 0 0 0 => trap: out of bounds array access
;; run: pair_ahead 0 40 90 0 0 0 => i64:1640972577483225172
;; run: pair_ahead 0 44 90 0 0 0 => i64:-394663947450079853
;; run: pair_ahead 0 45 90 0 0 0 => trap: out of bounds array access
;; run: pair_cross 0 40 90 0 0 0 => i64:-6089497017154630822
;; run: pair_cross 0 45 90 0 0 0 => trap: out of bounds array access
;; run: odd_ahead 0 40 90 0 0 0 => i64:-3656918630311745514
;; run: odd_ahead 0 43 90 0 0 0 => i64:1610382726608817527
;; run: mem_ahead 0 80 90 0 0 0 => i64:-1351765293624343953
;; run: mem_ahead 100 60 200 0 0 0 => i64:7577692140433013693
;; run: mem_behind 0 80 90 0 0 0 => i64:-6919733760177827523
;; run: mem_behind 100 60 200 0 0 0 => i64:-917565562138081502
;; run: mem_part 0 80 90 0 0 0 => i64:-8693830421274029230
;; run: mem_part_first 0 80 90 0 0 0 => i64:4001774697874719896
;; run: mem_store_first 0 80 90 0 0 0 => i64:-3845323180751947313
;; run: near1 0 60 90 90 0 0 => i64:8188215098934398918
;; run: near1 0 60 90 -2 0 0 => i64:-972125654601557002
;; run: nearb1 0 60 90 90 0 0 => i64:6831481299499318410
;; run: nearb1 0 60 90 -2 0 0 => i64:-3553010676269907756
;; run: nearp1 1 40 90 90 0 -1 => i64:1042582452732995745
;; run: nearp1 1 40 90 -2 0 -1 => i64:-1197012030649010531
;; run: nearp1 0 40 90 -2 0 1 => i64:-8236769893526238200
;; run: nearp1 0 40 90 90 0 1 => i64:-2681666583549380167
;; run: near2 0 60 90 90 0 0 => i64:6807270601770173975
;; run: near2 0 60 90 -2 0 0 => i64:-7682085398258930862
;; run: nearb2 0 60 90 90 0 0 => i64:6551048647894974725
;; run: nearb2 0 60 90 -2 0 0 => i64:6586021064090272815
;; run: nearp2 2 40 90 90 0 -2 => i64:-599514132894606981
;; run: nearp2 2 40 90 -2 0 -2 => i64:-2467678629837894430
;; run: nearp2 0 40 90 -2 0 2 => i64:9075569910985314478
;; run: nearp2 0 40 90 90 0 2 => i64:5301536469871806168
;; run: near4 0 60 90 90 0 0 => i64:-2303402683979215291
;; run: near4 0 60 90 -2 0 0 => i64:5424959601922071448
;; run: nearb4 0 60 90 90 0 0 => i64:7592922643731512142
;; run: nearb4 0 60 90 -2 0 0 => i64:-792422185125539691
;; run: nearp4 4 40 90 90 0 -4 => i64:4905782954286949604
;; run: nearp4 4 40 90 -2 0 -4 => i64:-6648354347100969411
;; run: nearp4 0 40 90 -2 0 4 => i64:1577064555360145830
;; run: nearp4 0 40 90 90 0 4 => i64:2440480665683405224
;; run: near5 0 60 90 90 0 0 => i64:8635378042440877575
;; run: near5 0 60 90 -2 0 0 => i64:1559462733740298579
;; run: nearb5 0 60 90 90 0 0 => i64:4544024721830288559
;; run: nearb5 0 60 90 -2 0 0 => i64:-2938508379932661926
;; run: nearp5 5 40 90 90 0 -5 => i64:-823331391435766390
;; run: nearp5 5 40 90 -2 0 -5 => i64:3644720975297746248
;; run: nearp5 0 40 90 -2 0 5 => i64:-6757296333575636602
;; run: nearp5 0 40 90 90 0 5 => i64:4808171345542620591
;; run: near8 0 60 90 90 0 0 => i64:2214713649534658225
;; run: near8 0 60 90 -2 0 0 => i64:-1823631089706912873
;; run: nearb8 0 60 90 90 0 0 => i64:-3928513605079601980
;; run: nearb8 0 60 90 -2 0 0 => i64:105734630400695709
;; run: nearp8 8 40 90 90 0 -8 => i64:-5825019029564365435
;; run: nearp8 8 40 90 -2 0 -8 => i64:7085375190937295587
;; run: nearp8 0 40 90 -2 0 8 => i64:839306495958705496
;; run: nearp8 0 40 90 90 0 8 => i64:-1857481891875537874
;; run: near40 0 60 90 90 0 0 => trap: out of bounds array access
;; run: near40 0 60 90 -2 0 0 => trap: out of bounds array access
;; run: nearb40 0 60 90 90 0 0 => trap: out of bounds array access
;; run: nearb40 0 60 90 -2 0 0 => trap: out of bounds array access
;; run: nearp40 40 40 90 90 0 -40 => i64:-785388667608300010
;; run: nearp40 40 40 90 -2 0 -40 => i64:-321853304807073658
;; run: nearp40 0 40 90 -2 0 40 => i64:-7135928097418656184
;; run: nearp40 0 40 90 90 0 40 => i64:5558470852546776761
;; run: three 0 90 90 90 90 0 => i64:2732102688793623726
;; run: three 0 90 90 90 -2 0 => i64:5309966353590867484
;; run: three 0 90 90 -2 -2 0 => i64:-4640113974511871558
;; run: three 0 90 90 90 89 0 => trap: out of bounds array access
;; run: beside 0 60 90 90 90 0 => i64:8488290235652126945
;; run: beside 0 60 90 -2 90 0 => i64:8269393498791180126
;; run: beside 0 60 90 90 -2 0 => i64:1084776048372511259
;; run: beside_dn 59 60 90 90 90 0 => i64:-596883507873990563
;; run: beside_dn 59 60 90 -2 90 0 => i64:-4477051412929970634
;; run: beside_get 0 40 90 90 90 0 => i64:-7461027377984373277
;; run: beside_get 0 40 90 -2 90 0 => i64:-2534322882820479156
;; run: beside_set 0 40 90 90 90 0 => i64:6740882278531523183
;; run: beside_set 0 40 90 -2 90 0 => i64:-2169362843913665653
;; run: touch_i32 3 4 200 -2 0 7 => i64:-9164762810920038661
;; run: touch_i32 3 4 200 -2 0 8 => i64:4432406508748551870
;; run: touch_i32 3 4 200 200 0 7 => i64:8359635414643028521
;; run: touch_i32 3 4 200 200 0 8 => i64:6418846372456833198
;; run: touch_i32 15 16 200 -2 0 31 => i64:8689302721059762148
;; run: touch_i32 15 16 200 -2 0 32 => i64:-7123053910129567729
;; run: touch_i32 15 16 200 200 0 31 => i64:8990943748944330419
;; run: touch_i32 15 16 200 200 0 32 => i64:2111485412246770238
;; run: touch_i64 1 2 200 -2 0 3 => i64:-6427379113586121961
;; run: touch_i64 1 2 200 -2 0 4 => i64:9196112002444392038
;; run: touch_i64 1 2 200 200 0 3 => i64:-4121266004882647512
;; run: touch_i64 1 2 200 200 0 4 => i64:-6483124145830757814
;; run: touch_i64 7 8 200 -2 0 15 => i64:-7522556843936460690
;; run: touch_i64 7 8 200 -2 0 16 => i64:-3161746900558710748
;; run: touch_i64 7 8 200 200 0 15 => i64:-8102587613757973975
;; run: touch_i64 7 8 200 200 0 16 => i64:7558855307502457433
;; run: touch_i16 7 8 200 -2 0 15 => i64:-3559947628756577753
;; run: touch_i16 7 8 200 -2 0 16 => i64:-5487482833041513594
;; run: touch_i16 7 8 200 200 0 15 => i64:6567725488552806022
;; run: touch_i16 7 8 200 200 0 16 => i64:9094082827279741056
;; run: touch_i16 31 32 200 -2 0 63 => i64:2308860040432340796
;; run: touch_i16 31 32 200 -2 0 64 => i64:4973779657308132283
;; run: touch_i16 31 32 200 200 0 63 => i64:8958879854706106740
;; run: touch_i16 31 32 200 200 0 64 => i64:5216853865831725181
;; run: wraps -8 60 90 90 0 8 => i64:7886069819891965853
;; run: wraps 1073741824 60 90 90 0 -1073741824 => i64:1234513400614158678
;; run: wraps 1073741824 91 90 90 0 -1073741824 => trap: out of bounds array access
;; run: wraps -8 60 90 90 0 7 => trap: out of bounds array access
;; run: wraps_k -8 90 90 0 0 0 => i64:-648129578649683210
;; run: wraps_k -9 40 90 0 0 0 => trap: out of bounds array access
;; run: wraps_k -8 91 90 0 0 0 => trap: out of bounds array access
;; run: wide 4294967298 60 90 90 0 0 => i64:-4788055378395437730
;; run: wide 1099511627776 90 90 90 0 0 => i64:4759448454450682141
;; run: wide 1099511627776 91 90 90 0 0 => trap: out of bounds array access
;; run: far 0 90 70090 0 0 0 => i64:5305671151221414961
;; run: far 0 91 70090 0 0 0 => trap: out of bounds array access
;; run: too_far -67108872 80 90 0 0 0 => i64:-7339110244286708112
;; run: too_far 0 1 90 0 0 0 => trap: out of bounds array access
;; run: turn 0 1 90 0 0 0 => i64:3994612835037319163
;; run: turn 4 80 90 0 0 0 => trap: out of bounds array access
;; run: steps 0 45 90 0 0 0 => i64:-6304075948276053888
;; run: steps 1 44 90 0 0 0 => i64:-228208005076564888
;; run: steps 1 45 90 0 0 0 => trap: out of bounds array access
;; run: ways2 0 45 90 45 0 0 => i64:-2244277006233460238
;; run: ways2 0 45 90 44 0 0 => trap: out of bounds array access
;; run: ways2 0 46 90 90 0 0 => trap: out of bounds array access
;; run: ways2 0 45 90 -2 0 0 => i64:-8679820932513093877
;; run: ways2st 0 45 45 90 0 0 => i64:-2272313245786505300
;; run: ways2st 0 45 45 89 0 0 => trap: out of bounds array access
;; run: ways2st 0 45 90 -2 0 0 => i64:-5325393402080228123
;; run: ways2dn 44 45 90 45 0 0 => i64:3487043806252675873
;; run: ways2dn 45 45 90 90 0 0 => trap: out of bounds array access
;; run: ways3 0 30 90 90 0 0 => i64:8490963141876337805
;; run: ways3 0 30 89 90 0 0 => trap: out of bounds array access
;; run: ways4 0 30 120 90 0 0 => i64:-143951107472393195
;; run: ways4 0 30 119 90 0 0 => trap: out of bounds array access
;; run: k2 => i64:-2244277006233460238
;; run: k2_1 => i64:-4585791012822076117
;; run: s2 0 45 90 45 0 0 => i64:-2244277006233460238
;; run: s2 1 44 90 46 0 0 => i64:-4585791012822076117
;; run: s2 0 54 90 45 0 0 => i64:-2244277006233460238
;; run: s2 1 53 90 46 0 0 => i64:-4585791012822076117
;; run: s2 0 7 5 5 5 0 => i64:-838516296229691914
;; run: s2 0 8 90 -1 9 0 => trap: null reference
;; run: s2 0 90 40 41 42 0 => i64:-4130588530153298684
;; run: k2_dn => i64:3105844549185653921
;; run: s2_dn 44 45 90 45 0 0 => i64:3105844549185653921
;; run: s2_dn 43 44 90 46 0 0 => i64:4354459177676029357
;; run: s2_dn 50 45 90 45 0 0 => i64:-2098353111741717250
;; run: s2_dn 6 7 5 5 5 0 => i64:840718206178390197
;; run: k2st => i64:-2272313245786505300
;; run: s2st 0 45 45 90 0 0 => i64:-2272313245786505300
;; run: s2st 0 54 45 90 0 0 => i64:-2272313245786505300
;; run: s2st 0 7 5 5 5 0 => i64:1333351500080184731
;; run: s2st 0 8 90 -1 9 0 => trap: null reference
;; run: s2st 0 90 40 41 42 0 => i64:-5533529771239487017
;; run: k2st_dn => i64:-6536522636192906391
;; run: s2st_dn 44 45 45 90 0 0 => i64:-6536522636192906391
;; run: s2st_dn 50 45 45 90 0 0 => i64:-4627890425951207479
;; run: s2st_dn 6 7 5 5 5 0 => i64:-5696727140429621378
;; run: k2st1 => i64:-1542400676728276581
;; run: s2st1 0 40 45 83 0 0 => i64:-1542400676728276581
;; run: s2st1 0 49 45 83 0 0 => i64:-1542400676728276581
;; run: s2st1 0 7 5 5 5 0 => i64:59541772188551124
;; run: s2st1 0 8 90 -1 9 0 => trap: null reference
;; run: s2st1 0 90 40 41 42 0 => i64:-583341038112434125
;; run: k2st1_dn => i64:7796517269422549733
;; run: s2st1_dn 39 40 45 83 0 0 => i64:7796517269422549733
;; run: s2st1_dn 45 40 45 83 0 0 => i64:-5892239532776569908
;; run: s2st1_dn 6 7 5 5 5 0 => i64:6208783209814714773
;; run: k2pair => i64:2311942022743576337
;; run: s2pair 0 45 90 0 0 0 => i64:2311942022743576337
;; run: s2pair 0 54 90 0 0 0 => i64:2311942022743576337
;; run: s2pair 0 7 5 5 5 0 => i64:-7872925369129967489
;; run: s2pair 0 8 90 -1 9 0 => i64:103325632084504638
;; run: s2pair 0 90 40 41 42 0 => i64:-7263131324748546399
;; run: k2pair_dn => i64:6288154682897897439
;; run: s2pair_dn 44 45 90 0 0 0 => i64:6288154682897897439
;; run: s2pair_dn 50 45 90 0 0 0 => i64:7918580159695519226
;; run: s2pair_dn 6 7 5 5 5 0 => i64:-3140947451312408894
;; run: k3 => i64:-2200412682623269673
;; run: s3 0 50 150 50 0 0 => i64:-2200412682623269673
;; run: s3 0 59 150 50 0 0 => i64:-2200412682623269673
;; run: s3 0 7 5 5 5 0 => i64:6709761539804052476
;; run: s3 0 8 90 -1 9 0 => trap: null reference
;; run: s3 0 90 40 41 42 0 => i64:-7435039307105719552
;; run: k3_dn => i64:8564028271848901695
;; run: s3_dn 49 50 150 50 0 0 => i64:8564028271848901695
;; run: s3_dn 55 50 150 50 0 0 => i64:1764247375256788553
;; run: s3_dn 6 7 5 5 5 0 => i64:6208783209814714773
;; run: k4 => i64:-6293615302829893978
;; run: s4 0 40 160 40 0 0 => i64:-6293615302829893978
;; run: s4 0 49 160 40 0 0 => i64:-6293615302829893978
;; run: s4 0 7 5 5 5 0 => i64:-7622186067693469790
;; run: s4 0 8 90 -1 9 0 => trap: null reference
;; run: s4 0 90 40 41 42 0 => i64:-4089787442357381110
;; run: k4_dn => i64:-5507547386178351876
;; run: s4_dn 39 40 160 40 0 0 => i64:-5507547386178351876
;; run: s4_dn 45 40 160 40 0 0 => i64:9093057065901367325
;; run: s4_dn 6 7 5 5 5 0 => i64:-6839792342851675900
;; run: k2of1 => i64:8425722305901128002
;; run: s2of1 0 45 90 0 0 0 => i64:8425722305901128002
;; run: s2of1 0 54 90 0 0 0 => i64:8425722305901128002
;; run: s2of1 0 7 5 5 5 0 => i64:-9200071897898966495
;; run: s2of1 0 8 90 -1 9 0 => i64:4988982567526678748
;; run: s2of1 0 90 40 41 42 0 => i64:7298436607671303030
;; run: k2of1_dn => i64:-2962276604958596083
;; run: s2of1_dn 44 45 90 0 0 0 => i64:-2962276604958596083
;; run: s2of1_dn 50 45 90 0 0 0 => i64:7918580159695519226
;; run: s2of1_dn 6 7 5 5 5 0 => i64:-3140947451312408894
;; run: k_ahead => i64:-394663947450079853
;; run: s_ahead 0 44 90 0 0 0 => i64:-394663947450079853
;; run: s_ahead 0 53 90 0 0 0 => i64:-394663947450079853
;; run: s_ahead 0 7 5 5 5 0 => i64:-180813060403549063
;; run: s_ahead 0 8 90 -1 9 0 => i64:-2686041632859432262
;; run: s_ahead 0 90 40 41 42 0 => i64:3099945018008588227
;; run: k_ahead_dn => i64:-2611396791487522584
;; run: s_ahead_dn 43 44 90 0 0 0 => i64:-2611396791487522584
;; run: s_ahead_dn 49 44 90 0 0 0 => i64:1880572767398445950
;; run: s_ahead_dn 6 7 5 5 5 0 => i64:-3140947451312408894
;; run: k_cross => i64:-678603640530938069
;; run: s_cross 0 44 90 0 0 0 => i64:-678603640530938069
;; run: s_cross 0 53 90 0 0 0 => i64:-678603640530938069
;; run: s_cross 0 7 5 5 5 0 => i64:-652328725112386637
;; run: s_cross 0 8 90 -1 9 0 => i64:2010271442576623047
;; run: s_cross 0 90 40 41 42 0 => i64:4188779219915605734
;; run: k_cross_dn => i64:-8182215522769838078
;; run: s_cross_dn 43 44 90 0 0 0 => i64:-8182215522769838078
;; run: s_cross_dn 49 44 90 0 0 0 => i64:1880572767398445950
;; run: s_cross_dn 6 7 5 5 5 0 => i64:-3140947451312408894
;; run: k_odd => i64:1610382726608817527
;; run: s_odd 0 43 90 0 0 0 => i64:1610382726608817527
;; run: s_odd 0 52 90 0 0 0 => i64:1610382726608817527
;; run: s_odd 0 7 5 5 5 0 => i64:-6807157834999573611
;; run: s_odd 0 8 90 -1 9 0 => i64:4783655348676688032
;; run: s_odd 0 90 40 41 42 0 => i64:358545681933583117
;; run: k_odd_dn => i64:7906796131988585379
;; run: s_odd_dn 42 43 90 0 0 0 => i64:7906796131988585379
;; run: s_odd_dn 48 43 90 0 0 0 => i64:1967756354234563386
;; run: s_odd_dn 6 7 5 5 5 0 => i64:-3140947451312408894
;; run: k_behind => i64:8228160169351268638
;; run: s_behind 0 44 90 0 0 0 => i64:8228160169351268638
;; run: s_behind 0 53 90 0 0 0 => i64:8228160169351268638
;; run: s_behind 0 7 5 5 5 0 => i64:-4590526999729113368
;; run: s_behind 0 8 90 -1 9 0 => i64:-8290287138789094262
;; run: s_behind 0 90 40 41 42 0 => i64:-581722858009532516
;; run: k_behind_dn => i64:5082605147699613528
;; run: s_behind_dn 43 44 90 0 0 0 => i64:5082605147699613528
;; run: s_behind_dn 49 44 90 0 0 0 => i64:1880572767398445950
;; run: s_behind_dn 6 7 5 5 5 0 => i64:-3140947451312408894
;; run: k_same => i64:5962452380560182602
;; run: s_same 0 44 90 -2 0 0 => i64:5962452380560182602
;; run: s_same 0 53 90 -2 0 0 => i64:5962452380560182602
;; run: s_same 0 7 5 5 5 0 => i64:5072972396685868711
;; run: s_same 0 8 90 -1 9 0 => trap: null reference
;; run: s_same 0 90 40 41 42 0 => i64:6073819225415659640
;; run: k_same_dn => i64:2944455608008520443
;; run: s_same_dn 43 44 90 -2 0 0 => i64:2944455608008520443
;; run: s_same_dn 49 44 90 -2 0 0 => i64:-5810372277229372029
;; run: s_same_dn 6 7 5 5 5 0 => i64:-5696727140429621378
;; run: k_turn => i64:4385476009233379936
;; run: s_turn 0 20 90 0 0 0 => i64:4385476009233379936
;; run: s_turn 0 29 90 0 0 0 => i64:2645666386472166929
;; run: s_turn 0 7 5 5 5 0 => i64:8897480563383744581
;; run: s_turn 0 8 90 -1 9 0 => i64:3496776272726020064
;; run: s_turn 0 90 40 41 42 0 => i64:-8013486885192534737
;; run: k_neg => i64:5617858315668712384
;; run: k_neg_1 => i64:6012218411667759232
;; run: s_neg 0 90 90 90 0 0 => i64:5617858315668712384
;; run: s_neg 0 90 90 -2 0 0 => i64:6012218411667759232
;; run: s_neg 0 99 90 90 0 0 => i64:5617858315668712384
;; run: s_neg 0 99 90 -2 0 0 => i64:6012218411667759232
;; run: s_neg 0 7 5 5 5 0 => i64:-6881261820485937771
;; run: s_neg 0 8 90 -1 9 0 => trap: null reference
;; run: s_neg 0 90 40 41 42 0 => i64:-4842368552478504585
;; run: k_swap => i64:2636753388914214148
;; run: k_swap_1 => i64:8860727408874380177
;; run: s_swap 0 45 90 90 0 0 => i64:2636753388914214148
;; run: s_swap 0 45 90 -2 0 0 => i64:8860727408874380177
;; run: s_swap 0 54 90 90 0 0 => i64:2636753388914214148
;; run: s_swap 0 54 90 -2 0 0 => i64:8860727408874380177
;; run: s_swap 0 7 5 5 5 0 => i64:2749329850485201891
;; run: s_swap 0 8 90 -1 9 0 => trap: null reference
;; run: s_swap 0 90 40 41 42 0 => i64:-6532819906201321224
;; run: k_swap_dn => i64:8372183103157813086
;; run: s_swap_dn 44 45 90 90 0 0 => i64:8372183103157813086
;; run: s_swap_dn 44 45 90 -2 0 0 => i64:-7292108775977215384
;; run: s_swap_dn 50 45 90 90 0 0 => i64:-5881860182276285993
;; run: s_swap_dn 6 7 5 5 5 0 => i64:-5696727140429621378
;; run: k_again => i64:-18681111799219239
;; run: k_again_1 => i64:5446563322073876099
;; run: s_again 0 44 90 88 44 0 => i64:-18681111799219239
;; run: s_again 0 44 90 -2 44 0 => i64:5446563322073876099
;; run: s_again 0 53 90 88 44 0 => i64:-18681111799219239
;; run: s_again 0 53 90 -2 44 0 => i64:5446563322073876099
;; run: s_again 0 7 5 5 5 0 => i64:-3469082851199705913
;; run: s_again 0 8 90 -1 9 0 => trap: null reference
;; run: s_again 0 90 40 41 42 0 => i64:4952014415970918377
;; run: k_again_dn => i64:5319883629461496139
;; run: s_again_dn 43 44 90 88 44 0 => i64:5319883629461496139
;; run: s_again_dn 43 44 90 -2 44 0 => i64:7227066053199407886
;; run: s_again_dn 49 44 90 88 44 0 => i64:-5885677417159249186
;; run: s_again_dn 6 7 5 5 5 0 => i64:7460969351734736168
;; run: k_ifs_i32 => i64:8470719348154215428
;; run: s_ifs_i32 0 45 90 45 0 0 => i64:8470719348154215428
;; run: s_ifs_i32 0 54 90 45 0 0 => trap: out of bounds array access
;; run: s_ifs_i32 0 7 5 5 5 0 => trap: out of bounds array access
;; run: s_ifs_i32 0 8 90 -1 9 0 => trap: null reference
;; run: s_ifs_i32 0 90 40 41 42 0 => trap: out of bounds array access
;; run: k_ifs_i32_dn => i64:-6146723884807188436
;; run: s_ifs_i32_dn 44 45 90 45 0 0 => i64:-6146723884807188436
;; run: s_ifs_i32_dn 50 45 90 45 0 0 => trap: out of bounds array access
;; run: s_ifs_i32_dn 6 7 5 5 5 0 => trap: out of bounds array access
;; run: k_ifs_i16 => i64:3813666488043639393
;; run: s_ifs_i16 0 45 90 45 0 0 => i64:3813666488043639393
;; run: s_ifs_i16 0 54 90 45 0 0 => trap: out of bounds array access
;; run: s_ifs_i16 0 7 5 5 5 0 => trap: out of bounds array access
;; run: s_ifs_i16 0 8 90 -1 9 0 => trap: null reference
;; run: s_ifs_i16 0 90 40 41 42 0 => trap: out of bounds array access
;; run: k_ifs_i16_dn => i64:8831532822208582728
;; run: s_ifs_i16_dn 44 45 90 45 0 0 => i64:8831532822208582728
;; run: s_ifs_i16_dn 50 45 90 45 0 0 => trap: out of bounds array access
;; run: s_ifs_i16_dn 6 7 5 5 5 0 => trap: out of bounds array access
;; run: k_ifs_f64 => i64:491551031352542935
;; run: s_ifs_f64 0 45 90 45 0 0 => i64:491551031352542935
;; run: s_ifs_f64 0 54 90 45 0 0 => trap: out of bounds array access
;; run: s_ifs_f64 0 7 5 5 5 0 => trap: out of bounds array access
;; run: s_ifs_f64 0 8 90 -1 9 0 => trap: null reference
;; run: s_ifs_f64 0 90 40 41 42 0 => trap: out of bounds array access
;; run: k_ifs_f64_dn => i64:7819015782625006267
;; run: s_ifs_f64_dn 44 45 90 45 0 0 => i64:7819015782625006267
;; run: s_ifs_f64_dn 50 45 90 45 0 0 => trap: out of bounds array access
;; run: s_ifs_f64_dn 6 7 5 5 5 0 => trap: out of bounds array access
;; run: s_base 0 40 90 40 0 0 => i64:-8633027773493179684
;; run: s_base 0 40 90 40 0 1 => i64:78213490816495991
;; run: s_base 0 40 90 40 0 2 => i64:-1179288942033328164
;; run: s_base 0 40 90 40 0 6 => i64:5658711401734344798
;; run: s_bases 0 40 90 40 0 0 => i64:-8633027773493179684
;; run: s_bases 0 40 90 40 0 1 => i64:-1179288942033328164
;; run: s_bases 0 40 90 40 0 2 => i64:4152308392736189503
;; run: s_bases 0 40 90 40 0 8 => i64:-1762549074885577940
;; run: s_bases 0 40 90 40 0 12 => i64:-3058737469477236214
;; run: s_bases 0 40 90 40 0 -1 => i64:-15181994254054762
;; run: s_bases_dn 39 40 90 40 0 0 => i64:468036393085183942
;; run: s_bases_dn 39 40 90 40 0 1 => i64:-1288731810259979432
;; run: s_bases_dn 39 40 90 40 0 2 => i64:-1392514391842332586
;; run: s_bases_dn 39 40 90 40 0 8 => i64:-1263993677884583960
;; run: s_bases_dn 39 40 90 40 0 9 => i64:-2559327485513097803
;; run: half 0 45 90 0 0 0 => i64:8425722305901128002
;; run: half 0 46 91 0 0 0 => trap: out of bounds array access
;; run: quad 0 22 90 0 0 0 => i64:8198900492731608141
;; run: quad 0 23 90 0 0 0 => trap: out of bounds array access
;; run: if_store 0 90 90 90 0 0 => i64:5685182935100491704
;; run: if_store 0 90 90 40 0 0 => trap: out of bounds array access
;; run: if_store 0 90 90 89 0 0 => i64:3812293188890011724
;; run: if_store 0 90 90 -1 0 0 => trap: null reference
;; run: if_store 0 90 90 -2 0 0 => i64:1413820225183166575
;; run: if_never 0 90 90 90 0 0 => i64:2485078624342225722
;; run: if_never 0 90 90 40 0 0 => i64:2126384277314295538
;; run: if_never 0 90 90 0 0 0 => i64:-6560624794534191856
;; run: if_never 0 90 90 -1 0 0 => i64:-6560624794534191856
;; run: if_never_dn 89 90 90 45 0 0 => i64:7225921371229712058
;; run: if_never_dn 89 90 90 44 0 0 => i64:1917174804294242117
;; run: if_never_dn 89 90 90 0 0 0 => i64:1293586352514486809
;; run: if_never_dn 89 44 90 45 0 0 => i64:6675523200807148772
;; run: if_same 0 90 90 0 0 0 => i64:-5110792370287770485
;; run: if_same 0 91 90 0 0 0 => trap: out of bounds array access
;; run: if_both 0 90 90 90 0 0 => i64:-584797039698699266
;; run: if_both 0 90 90 40 0 0 => trap: out of bounds array access
;; run: if_both 0 90 90 89 0 0 => trap: out of bounds array access
;; run: if_both 0 90 90 -1 0 0 => trap: null reference
;; run: if_both 0 90 90 -2 0 0 => i64:-8575858115360089813
;; run: if_below 0 90 90 0 0 0 => i64:540805616331311604
;; run: if_below 0 89 89 0 0 0 => i64:-7147282858731927662
;; run: sel 0 90 90 90 0 0 => i64:7838263776966377694
;; run: sel 0 90 90 40 0 0 => trap: out of bounds array access
;; run: sel 0 90 90 89 0 0 => trap: out of bounds array access
;; run: sel 0 90 90 -1 0 0 => trap: null reference
;; run: sel 0 90 90 -2 0 0 => i64:-4252091889661661936
;; run: largest 0 90 90 0 0 0 => i64:-6783695627312363219
;; run: largest 0 5 90 0 0 0 => i64:-1005367967759642792
;; run: from_mem 0 90 90 0 0 0 => i64:-1899495711139315477
;; run: from_mem 0 91 90 0 0 0 => trap: out of bounds array access
;; run: from_mem 16324 56 16384 0 0 0 => i64:-289014148729432604
;; run: from_mem 16324 57 16384 0 0 0 => trap: out of bounds memory access
;; run: to_mem 0 90 90 0 0 0 => i64:5815579085044930412
;; run: to_mem 0 91 90 0 0 0 => trap: out of bounds array access
;; run: to_mem 65476 60 65536 0 0 0 => i64:-3445612020097633822
;; run: to_mem 65476 61 65545 0 0 0 => trap: out of bounds memory access
;; run: top_copy 0 0 90 90 0 0 => i64:1121851620714817475
;; run: top_copy 0 1 90 90 0 0 => i64:-332062800276832502
;; run: top_copy 0 2 90 90 0 0 => i64:6540213707787653232
;; run: top_copy 0 16 90 90 0 0 => i64:-259751117363816523
;; run: top_copy 0 40 90 90 0 0 => i64:-835789571960360421
;; run: top_copy 0 90 90 90 0 0 => i64:-1818563562477995031
;; run: top_copy 0 91 90 90 0 0 => trap: out of bounds array access
;; run: top_copy 5 -5 90 90 0 0 => i64:8083161998730297341
;; run: top_copy 0 0 -1 -1 0 0 => i64:0
;; run: top_copy 0 1 -1 90 0 0 => trap: null reference
;; run: top_copy -1 9 90 90 0 0 => trap: out of bounds array access
;; run: top_axpy 0 0 90 90 0 0 => i64:1472967952872154887
;; run: top_axpy 0 1 90 90 0 0 => i64:-442022577376035605
;; run: top_axpy 0 2 90 90 0 0 => i64:-6109388491414309092
;; run: top_axpy 0 16 90 90 0 0 => i64:8012530065140265512
;; run: top_axpy 0 40 90 90 0 0 => i64:3487610819698598532
;; run: top_axpy 0 90 90 90 0 0 => i64:-4802569305042832189
;; run: top_axpy 0 91 90 90 0 0 => trap: out of bounds array access
;; run: top_axpy 5 -5 90 90 0 0 => i64:4015287840604864302
;; run: top_axpy 0 0 -1 -1 0 0 => i64:0
;; run: top_axpy 0 1 -1 90 0 0 => trap: null reference
;; run: top_axpy -1 9 90 90 0 0 => trap: out of bounds array access
;; run: top_dot 0 0 90 90 0 0 => i64:1121851620714817475
;; run: top_dot 0 1 90 90 0 0 => i64:7340278446908221251
;; run: top_dot 0 2 90 90 0 0 => i64:2472155627562061795
;; run: top_dot 0 16 90 90 0 0 => i64:-3062459278908183604
;; run: top_dot 0 40 90 90 0 0 => i64:-6063419755332515917
;; run: top_dot 0 90 90 90 0 0 => i64:-1071630841219574559
;; run: top_dot 0 91 90 90 0 0 => trap: out of bounds array access
;; run: top_dot 5 -5 90 90 0 0 => i64:8083161998730297341
;; run: top_dot 0 0 -1 -1 0 0 => i64:0
;; run: top_dot 0 1 -1 90 0 0 => trap: null reference
;; run: top_dot -1 9 90 90 0 0 => trap: out of bounds array access
;; run: top_fill 0 0 90 90 0 0 => i64:-6916384767749736687
;; run: top_fill 0 1 90 90 0 0 => i64:252697687679258811
;; run: top_fill 0 2 90 90 0 0 => i64:-9076313754550941676
;; run: top_fill 0 16 90 90 0 0 => i64:-5904248442391836712
;; run: top_fill 0 40 90 90 0 0 => i64:2377503648353906293
;; run: top_fill 0 90 90 90 0 0 => i64:-9139147510683755450
;; run: top_fill 0 91 90 90 0 0 => trap: out of bounds array access
;; run: top_fill 5 -5 90 90 0 0 => i64:-1338747888363416553
;; run: top_fill 0 0 -1 -1 0 0 => i64:0
;; run: top_fill 0 1 -1 90 0 0 => trap: null reference
;; run: top_fill -1 9 90 90 0 0 => trap: out of bounds array access
;; run: bottom_copy 0 0 90 90 0 0 => i64:-332062800276832502
;; run: bottom_copy 0 1 90 90 0 0 => i64:-332062800276832502
;; run: bottom_copy 0 2 90 90 0 0 => i64:6540213707787653232
;; run: bottom_copy 0 16 90 90 0 0 => i64:-259751117363816523
;; run: bottom_copy 0 40 90 90 0 0 => i64:-835789571960360421
;; run: bottom_copy 0 90 90 90 0 0 => i64:-1818563562477995031
;; run: bottom_copy 0 91 90 90 0 0 => trap: out of bounds array access
;; run: bottom_copy 5 -5 90 90 0 0 => i64:-5181642493169309284
;; run: bottom_copy 0 0 -1 -1 0 0 => trap: null reference
;; run: bottom_copy 0 1 -1 90 0 0 => trap: null reference
;; run: bottom_copy -1 9 90 90 0 0 => trap: out of bounds array access
;; run: bottom_axpy 0 0 90 90 0 0 => i64:-442022577376035605
;; run: bottom_axpy 0 1 90 90 0 0 => i64:-442022577376035605
;; run: bottom_axpy 0 2 90 90 0 0 => i64:-6109388491414309092
;; run: bottom_axpy 0 16 90 90 0 0 => i64:8012530065140265512
;; run: bottom_axpy 0 40 90 90 0 0 => i64:3487610819698598532
;; run: bottom_axpy 0 90 90 90 0 0 => i64:-4802569305042832189
;; run: bottom_axpy 0 91 90 90 0 0 => trap: out of bounds array access
;; run: bottom_axpy 5 -5 90 90 0 0 => i64:-4161762699906450632
;; run: bottom_axpy 0 0 -1 -1 0 0 => trap: null reference
;; run: bottom_axpy 0 1 -1 90 0 0 => trap: null reference
;; run: bottom_axpy -1 9 90 90 0 0 => trap: out of bounds array access
;; run: bottom_dot 0 0 90 90 0 0 => i64:7340278446908221251
;; run: bottom_dot 0 1 90 90 0 0 => i64:7340278446908221251
;; run: bottom_dot 0 2 90 90 0 0 => i64:2472155627562061795
;; run: bottom_dot 0 16 90 90 0 0 => i64:-3062459278908183604
;; run: bottom_dot 0 40 90 90 0 0 => i64:-6063419755332515917
;; run: bottom_dot 0 90 90 90 0 0 => i64:-1071630841219574559
;; run: bottom_dot 0 91 90 90 0 0 => trap: out of bounds array access
;; run: bottom_dot 5 -5 90 90 0 0 => i64:-723841767945685496
;; run: bottom_dot 0 0 -1 -1 0 0 => trap: null reference
;; run: bottom_dot 0 1 -1 90 0 0 => trap: null reference
;; run: bottom_dot -1 9 90 90 0 0 => trap: out of bounds array access
;; run: bottom_fill 0 0 90 90 0 0 => i64:252697687679258811
;; run: bottom_fill 0 1 90 90 0 0 => i64:252697687679258811
;; run: bottom_fill 0 2 90 90 0 0 => i64:-9076313754550941676
;; run: bottom_fill 0 16 90 90 0 0 => i64:-5904248442391836712
;; run: bottom_fill 0 40 90 90 0 0 => i64:2377503648353906293
;; run: bottom_fill 0 90 90 90 0 0 => i64:-9139147510683755450
;; run: bottom_fill 0 91 90 90 0 0 => trap: out of bounds array access
;; run: bottom_fill 5 -5 90 90 0 0 => i64:-8802424242468327067
;; run: bottom_fill 0 0 -1 -1 0 0 => trap: null reference
;; run: bottom_fill 0 1 -1 90 0 0 => trap: null reference
;; run: bottom_fill -1 9 90 90 0 0 => trap: out of bounds array access
;; run: ne_copy 0 1 90 90 0 0 => i64:-332062800276832502
;; run: ne_copy 0 2 90 90 0 0 => i64:6540213707787653232
;; run: ne_copy 0 16 90 90 0 0 => i64:-259751117363816523
;; run: ne_copy 0 40 90 90 0 0 => i64:-835789571960360421
;; run: ne_copy 0 90 90 90 0 0 => i64:-1818563562477995031
;; run: ne_copy 0 91 90 90 0 0 => trap: out of bounds array access
;; run: ne_copy 0 1 -1 90 0 0 => trap: null reference
;; run: ne_copy -1 9 90 90 0 0 => trap: out of bounds array access
;; run: ne_axpy 0 1 90 90 0 0 => i64:-442022577376035605
;; run: ne_axpy 0 2 90 90 0 0 => i64:-6109388491414309092
;; run: ne_axpy 0 16 90 90 0 0 => i64:8012530065140265512
;; run: ne_axpy 0 40 90 90 0 0 => i64:3487610819698598532
;; run: ne_axpy 0 90 90 90 0 0 => i64:-4802569305042832189
;; run: ne_axpy 0 91 90 90 0 0 => trap: out of bounds array access
;; run: ne_axpy 0 1 -1 90 0 0 => trap: null reference
;; run: ne_axpy -1 9 90 90 0 0 => trap: out of bounds array access
;; run: ne_dot 0 1 90 90 0 0 => i64:7340278446908221251
;; run: ne_dot 0 2 90 90 0 0 => i64:2472155627562061795
;; run: ne_dot 0 16 90 90 0 0 => i64:-3062459278908183604
;; run: ne_dot 0 40 90 90 0 0 => i64:-6063419755332515917
;; run: ne_dot 0 90 90 90 0 0 => i64:-1071630841219574559
;; run: ne_dot 0 91 90 90 0 0 => trap: out of bounds array access
;; run: ne_dot 0 1 -1 90 0 0 => trap: null reference
;; run: ne_dot -1 9 90 90 0 0 => trap: out of bounds array access
;; run: ne_fill 0 1 90 90 0 0 => i64:252697687679258811
;; run: ne_fill 0 2 90 90 0 0 => i64:-9076313754550941676
;; run: ne_fill 0 16 90 90 0 0 => i64:-5904248442391836712
;; run: ne_fill 0 40 90 90 0 0 => i64:2377503648353906293
;; run: ne_fill 0 90 90 90 0 0 => i64:-9139147510683755450
;; run: ne_fill 0 91 90 90 0 0 => trap: out of bounds array access
;; run: ne_fill 0 1 -1 90 0 0 => trap: null reference
;; run: ne_fill -1 9 90 90 0 0 => trap: out of bounds array access
;; run: rnd0 0 40 48 48 48 0 => i64:-9170543947533128955
;; run: rnd0 0 40 18 0 0 0 => i64:-5645994168666685467
;; run: rnd1 63 64 164 164 164 0 => i64:5564661130760460699
;; run: rnd1 63 64 164 -2 164 0 => i64:-7464282426942934567
;; run: rnd1 63 64 164 -2 -2 0 => i64:-7464282426942934567
;; run: rnd1 63 64 164 147 164 0 => i64:-6546348911577757348
;; run: rnd2 0 70 78 78 78 0 => i64:8462438662751348226
;; run: rnd2 0 70 78 -2 78 0 => i64:3387703366399121373
;; run: rnd2 0 70 78 -2 -2 0 => i64:3387703366399121373
;; run: rnd2 0 70 78 71 78 0 => trap: out of bounds array access
;; run: rnd3 0 33 45 45 45 0 => i64:-2926074856709425509
;; run: rnd3 0 33 45 -2 45 0 => i64:4794086716735954342
;; run: rnd3 0 33 45 -2 -2 0 => i64:4794086716735954342
;; run: rnd3 0 33 45 37 45 0 => i64:-915386659192247633
;; run: rnd4 0 64 72 72 72 0 => i64:-7093765308003395668
;; run: rnd4 0 64 42 0 0 0 => trap: out of bounds array access
;; run: rnd5 0 64 140 140 140 0 => i64:8832387534139502932
;; run: rnd5 0 64 140 -2 140 0 => i64:1094704324959523341
;; run: rnd5 0 64 140 -2 -2 0 => i64:1094704324959523341
;; run: rnd5 0 64 140 108 140 0 => trap: out of bounds array access
;; run: rnd6 32 33 135 135 135 0 => i64:-2266945046949073784
;; run: rnd6 32 33 105 0 0 0 => trap: out of bounds array access
;; run: rnd7 69 70 152 152 152 0 => i64:2490402059665935966
;; run: rnd7 69 70 122 0 0 0 => trap: out of bounds array access
;; run: rnd8 0 40 48 48 48 0 => i64:2645387519949493573
;; run: rnd8 0 40 18 0 0 0 => trap: out of bounds array access
;; run: rnd9 0 40 60 60 60 0 => i64:6360796089808687285
;; run: rnd9 0 40 60 -2 60 0 => i64:4137241133882029033
;; run: rnd9 0 40 60 -2 -2 0 => i64:4137241133882029033
;; run: rnd9 0 40 60 39 60 0 => trap: out of bounds array access
;; run: rnd10 0 33 45 45 45 0 => i64:8396235750170890574
;; run: rnd10 0 33 45 -2 45 0 => i64:-584147202739343831
;; run: rnd10 0 33 45 -2 -2 0 => i64:-584147202739343831
;; run: rnd10 0 33 45 16 45 0 => i64:4417904509717251041
;; run: rnd11 0 64 72 72 72 0 => i64:7245091578221994141
;; run: rnd11 0 64 42 0 0 0 => trap: out of bounds array access
;; run: rnd12 0 33 69 69 69 0 => i64:5529588314893021031
;; run: rnd12 0 33 39 0 0 0 => i64:1853495999145942153
;; run: rnd13 0 64 76 76 76 0 => i64:5844234997477123906
;; run: rnd13 0 64 76 -2 76 0 => i64:-6803055285877244842
;; run: rnd13 0 64 76 -2 -2 0 => i64:-6803055285877244842
;; run: rnd13 0 64 76 58 76 0 => i64:3424521487246486320
;; run: rnd14 0 64 264 264 264 0 => i64:8807400831052099718
;; run: rnd14 0 64 264 -2 264 0 => i64:5362993677448926043
;; run: rnd14 0 64 264 -2 -2 0 => i64:3019625795983646268
;; run: rnd14 0 64 264 229 264 0 => trap: out of bounds array access
;; run: rnd15 0 64 140 140 140 0 => i64:4249189599080184610
;; run: rnd15 0 64 140 -2 140 0 => i64:-3526022660699059450
;; run: rnd15 0 64 140 -2 -2 0 => i64:-3526022660699059450
;; run: rnd15 0 64 140 101 140 0 => i64:-8081315868683393392
;; run: rnd16 0 33 74 74 74 0 => i64:8446944619511767443
;; run: rnd16 0 33 74 -2 74 0 => i64:-327865971207032122
;; run: rnd16 0 33 74 -2 -2 0 => i64:-327865971207032122
;; run: rnd16 0 33 74 48 74 0 => i64:-5469677122114542375
;; run: rnd17 0 40 168 168 168 0 => i64:-3845067174377497977
;; run: rnd17 0 40 168 -2 168 0 => i64:-6348914482864105204
;; run: rnd17 0 40 168 -2 -2 0 => i64:-6348914482864105204
;; run: rnd17 0 40 168 131 168 0 => trap: out of bounds array access
;; run: rnd18 69 70 106 106 106 0 => i64:-5528252839277941754
;; run: rnd18 69 70 76 0 0 0 => trap: out of bounds array access
;; run: rnd19 0 64 84 84 84 0 => i64:-8352727136797423305
;; run: rnd19 0 64 84 -2 84 0 => i64:8286964976536666833
;; run: rnd19 0 64 84 -2 -2 0 => i64:-2014744791755147477
;; run: rnd19 0 64 84 49 84 0 => i64:-2276688392946997342
;; run: rnd20 0 33 69 69 69 0 => i64:8968890966867608672
;; run: rnd20 0 33 69 -2 69 0 => i64:8881736027344878903
;; run: rnd20 0 33 69 -2 -2 0 => i64:8881736027344878903
;; run: rnd20 0 33 69 50 69 0 => i64:2886986483791021902
;; run: rnd21 69 70 82 82 82 0 => i64:-8476985003177456358
;; run: rnd21 69 70 52 0 0 0 => i64:5590944111232954892
;; run: rnd22 0 33 41 41 41 0 => i64:78856710987414217
;; run: rnd22 0 33 11 0 0 0 => i64:-7056485869068181219
;; run: rnd23 0 64 136 136 136 0 => i64:-7959356510904536851
;; run: rnd23 0 64 136 -2 136 0 => i64:6709584415598884714
;; run: rnd23 0 64 136 -2 -2 0 => i64:6709584415598884714
;; run: rnd23 0 64 136 110 136 0 => trap: out of bounds array access
;; run: rnd24 39 40 132 132 132 0 => i64:-1037898716929730630
;; run: rnd24 39 40 132 -2 132 0 => i64:7212037718879498836
;; run: rnd24 39 40 132 -2 -2 0 => i64:7212037718879498836
;; run: rnd24 39 40 132 101 132 0 => i64:-3221146144905314422
;; run: rnd25 0 33 86 86 86 0 => i64:-4435626785473895056
;; run: rnd25 0 33 86 -2 86 0 => i64:-8618001777981219450
;; run: rnd25 0 33 86 -2 -2 0 => i64:-8618001777981219450
;; run: rnd25 0 33 86 78 86 0 => trap: out of bounds array access
;; run: rnd26 0 33 69 69 69 0 => i64:-5259966457603254536
;; run: rnd26 0 33 39 0 0 0 => i64:-2316658756754800457
;; run: rnd27 0 70 78 78 78 0 => i64:5659430661906465239
;; run: rnd27 0 70 48 0 0 0 => trap: out of bounds array access
;; run: rnd28 0 40 60 60 60 0 => i64:-294909893398924838
;; run: rnd28 0 40 30 0 0 0 => trap: out of bounds array access
;; run: rnd29 0 33 86 86 86 0 => i64:-306360909658294534
;; run: rnd29 0 33 86 -2 86 0 => i64:422749744163580749
;; run: rnd29 0 33 86 -2 -2 0 => i64:5312544656463648601
;; run: rnd29 0 33 86 51 86 0 => i64:3507000846890871350
;; run: rnd30 0 33 140 140 140 0 => i64:4903989819030451736
;; run: rnd30 0 33 140 -2 140 0 => i64:4776095509348907265
;; run: rnd30 0 33 140 -2 -2 0 => i64:4776095509348907265
;; run: rnd30 0 33 140 109 140 0 => trap: out of bounds array access
;; run: rnd31 0 64 140 140 140 0 => i64:-5687244025995293634
;; run: rnd31 0 64 140 -2 140 0 => i64:-1912890955729617410
;; run: rnd31 0 64 140 -2 -2 0 => i64:-1912890955729617410
;; run: rnd31 0 64 140 133 140 0 => i64:-6301331095394502078
;; run: rnd32 39 40 48 48 48 0 => i64:-648077582066908716
;; run: rnd32 39 40 48 -2 48 0 => i64:-8957835905372518745
;; run: rnd32 39 40 48 -2 -2 0 => i64:-8957835905372518745
;; run: rnd32 39 40 48 40 48 0 => i64:-5649475853865929445
;; run: rnd33 0 64 200 200 200 0 => i64:-6409605937781944379
;; run: rnd33 0 64 170 0 0 0 => trap: out of bounds array access
;; run: rnd34 0 70 82 82 82 0 => i64:-6039835632381530001
;; run: rnd34 0 70 52 0 0 0 => trap: out of bounds array access
;; run: rnd35 0 33 152 152 152 0 => i64:8927571219046072859
;; run: rnd35 0 33 152 -2 152 0 => i64:2535133896116121304
;; run: rnd35 0 33 152 -2 -2 0 => i64:-284391040342255765
;; run: rnd35 0 33 152 119 152 0 => trap: out of bounds array access
;; run: rnd36 69 70 300 300 300 0 => i64:6635472350060524508
;; run: rnd36 69 70 300 -2 300 0 => i64:947834392242937573
;; run: rnd36 69 70 300 -2 -2 0 => i64:947834392242937573
;; run: rnd36 69 70 300 263 300 0 => trap: out of bounds array access
;; run: rnd37 0 64 164 164 164 0 => i64:7515463003264248278
;; run: rnd37 0 64 164 -2 164 0 => i64:-4391556698143301768
;; run: rnd37 0 64 164 -2 -2 0 => i64:-4391556698143301768
;; run: rnd37 0 64 164 135 164 0 => i64:536111976720603352
;; run: rnd38 32 33 41 41 41 0 => i64:7058693867478443691
;; run: rnd38 32 33 41 -2 41 0 => i64:-1703269236628746583
;; run: rnd38 32 33 41 -2 -2 0 => i64:-1703269236628746583
;; run: rnd38 32 33 41 13 41 0 => trap: out of bounds array access
;; run: rnd39 0 40 88 88 88 0 => i64:-8686429757500676584
;; run: rnd39 0 40 58 0 0 0 => trap: out of bounds array access
;; run: rnd40 63 64 140 140 140 0 => i64:-8468860814352000068
;; run: rnd40 63 64 140 -2 140 0 => i64:9039780463648713221
;; run: rnd40 63 64 140 -2 -2 0 => i64:-6010615413329222286
;; run: rnd40 63 64 140 116 140 0 => i64:3585250474654920039
;; run: rnd41 0 64 292 292 292 0 => i64:1597770555855802634
;; run: rnd41 0 64 292 -2 292 0 => i64:7420412329000789696
;; run: rnd41 0 64 292 -2 -2 0 => i64:794686042933440959
;; run: rnd41 0 64 292 255 292 0 => i64:-797981443726448467
;; run: rnd42 0 70 90 90 90 0 => i64:2272434685437302462
;; run: rnd42 0 70 60 0 0 0 => trap: out of bounds array access
;; run: rnd43 0 40 156 156 156 0 => i64:7183729619193081838
;; run: rnd43 0 40 126 0 0 0 => trap: out of bounds array access
;; run: rnd44 0 70 292 292 292 0 => i64:5311420517936500568
;; run: rnd44 0 70 292 -2 292 0 => i64:-1022619228247702227
;; run: rnd44 0 70 292 -2 -2 0 => i64:151719628435089969
;; run: rnd44 0 70 292 286 292 0 => i64:5240651050186005701
;; run: rnd45 32 33 45 45 45 0 => i64:865017049368401462
;; run: rnd45 32 33 45 -2 45 0 => i64:3605812439535583797
;; run: rnd45 32 33 45 -2 -2 0 => i64:2184930803991994923
;; run: rnd45 32 33 45 33 45 0 => trap: out of bounds array access
;; run: rnd46 0 40 48 48 48 0 => i64:4526364335636862359
;; run: rnd46 0 40 18 0 0 0 => trap: out of bounds array access
;; run: rnd47 39 40 52 52 52 0 => i64:-2756948616922373216
;; run: rnd47 39 40 22 0 0 0 => i64:-2518839557211975614
;; run: rnd48 0 70 82 82 82 0 => i64:8322603310238300497
;; run: rnd48 0 70 82 -2 82 0 => i64:3962792970418807551
;; run: rnd48 0 70 82 -2 -2 0 => i64:3962792970418807551
;; run: rnd48 0 70 82 56 82 0 => trap: out of bounds array access
;; run: rnd49 0 40 172 172 172 0 => i64:-1707321164897504295
;; run: rnd49 0 40 142 0 0 0 => trap: out of bounds array access
;; run: rnd50 32 33 86 86 86 0 => i64:-1412363509823251028
;; run: rnd50 32 33 86 -2 86 0 => i64:-4151787679976045500
;; run: rnd50 32 33 86 -2 -2 0 => i64:-713134450280468040
;; run: rnd50 32 33 86 59 86 0 => trap: out of bounds array access
;; run: rnd51 39 40 52 52 52 0 => i64:-6500497758972617422
;; run: rnd51 39 40 52 -2 52 0 => i64:-3211864020197657944
;; run: rnd51 39 40 52 -2 -2 0 => i64:-3211864020197657944
;; run: rnd51 39 40 52 35 52 0 => trap: out of bounds array access
;; run: rnd52 39 40 76 76 76 0 => i64:-2929263649804380424
;; run: rnd52 39 40 76 -2 76 0 => i64:2738293886487926742
;; run: rnd52 39 40 76 -2 -2 0 => i64:2738293886487926742
;; run: rnd52 39 40 76 56 76 0 => i64:6198322870908207308
;; run: rnd53 0 40 52 52 52 0 => i64:7970878205605277045
;; run: rnd53 0 40 22 0 0 0 => i64:-2508742175187275474
;; run: rnd54 32 33 53 53 53 0 => i64:1728173084039510251
;; run: rnd54 32 33 53 -2 53 0 => i64:-7400361534414829946
;; run: rnd54 32 33 53 -2 -2 0 => i64:-7400361534414829946
;; run: rnd54 32 33 53 41 53 0 => trap: out of bounds array access
;; run: rnd55 0 40 52 52 52 0 => i64:8470632548802395620
;; run: rnd55 0 40 52 -2 52 0 => i64:-4044829626166186151
;; run: rnd55 0 40 52 -2 -2 0 => i64:-4044829626166186151
;; run: rnd55 0 40 52 20 52 0 => trap: out of bounds array access
;; run: rnd56 63 64 76 76 76 0 => i64:8295773377548811295
;; run: rnd56 63 64 46 0 0 0 => trap: out of bounds array access
;; run: rnd57 0 70 90 90 90 0 => i64:-1966167379502666163
;; run: rnd57 0 70 90 -2 90 0 => i64:5116077048694696875
;; run: rnd57 0 70 90 -2 -2 0 => i64:5116077048694696875
;; run: rnd57 0 70 90 51 90 0 => trap: out of bounds array access
;; run: rnd58 0 64 148 148 148 0 => i64:2915273110252620622
;; run: rnd58 0 64 148 -2 148 0 => i64:-2980774657501176334
;; run: rnd58 0 64 148 -2 -2 0 => i64:-2980774657501176334
;; run: rnd58 0 64 148 109 148 0 => trap: out of bounds array access
;; run: rnd59 0 40 92 92 92 0 => i64:-1139545069969869945
;; run: rnd59 0 40 62 0 0 0 => i64:-2248772505022670488
;; run: reread 90 => i32:8052126
;; run: reread 2 => i32:0
;; run: around 90 5 => i32:143949955
;; run: around 3 5 => i32:143949915
;; run: reread_all => i32:77
;; run: around_all 5 => i32:14
;; run: reread_once 11 => i32:77
;; run: around_once 5 => i32:313
;; run: within 90 90 => i64:-6322613062210612764
;; run: within 90 40 => i64:7425332728312647656
;; run: within 90 0 => i64:89
;; run: within 40 90 => i64:3844217136823939010
;; run: within 500000 5 => i64:2643602643359463752
;; run: within 500000 300000 => i64:7747137931835900113
;; run: next_to 16 1 => i64:-122285356763959031
;; run: next_to 17 5 => i64:-578266790194461154
;; run: next_to 40 13 => i64:-3051483767045385967
;; run: next_to 90 40 => i64:1312582468994650944
;; run: next_to 90 90 => i64:1312582468994650944
;; run: or_none 90 1 1 => i32:270
;; run: or_none 90 1 5 => i32:0
;; run: or_none 90 0 5 => i32:0
;; run: or_none 90 0 1 => trap: null reference
;; run: or_none 0 0 1 => i32:0
;; run: or_none_all 90 1 => i32:270
;; run: or_none_all 90 0 => trap: null reference
;; run: moves 90 7 => i64:-8160875914092140066
;; run: moves 3000 9000 => i64:-2630894317822350822
;; run: made 2 7 => i64:4955194059874344606
;; run: made 1000000 9 => i64:2559073244924201120
;; run: types 80 0 => i64:5333690626173437292
;; run: types 80 1 => i64:182712792371255750
;; run: held 90 => i64:-6905903107913060737
;; run: held 91 => trap: out of bounds array access
;; run: rows 1 => i64:-4795169194907723776
;; run: rows 2 => i64:1822907829209608613
;; run: rows 9 => i64:-5540375424804595281
;; run: rows 24 => i64:-9045402827177288861
(module
  (type $i8 (array (mut i8)))
  (type $i16 (array (mut i16)))
  (type $i32 (sub (array (mut i32))))
  (type $i64 (array (mut i64)))
  (type $f32 (array (mut f32)))
  (type $f64 (array (mut f64)))
  (type $sub (sub $i32 (array (mut i32))))
  (type $box (struct (field (ref null $i32)) (field i32)))
  (type $grid (array (mut (ref null $f64))))
  (memory 1)
  (func $fill (local $i i32)
    (loop $l
      (i32.store8 (local.get $i) (i32.shr_u (i32.mul (local.get $i) (i32.const 0x9E3779B1)) (i32.const 23)))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 65536)))))
  (start $fill)
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  (func $hash_mem (param $h i64) (result i64) (local $i i32)
    (loop $l
      (local.set $h (call $mix (local.get $h) (i64.load (local.get $i))))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 8))) (i32.const 65536))))
    (local.get $h))
  (func $new_i8 (param $n i32) (param $seed i32) (result (ref null $i8))
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i8))))
    (call $init_i8 (array.new_default $i8 (local.get $n)) (local.get $seed)))
  (func $init_i8 (param $a (ref $i8)) (param $seed i32) (result (ref $i8)) (local $j i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (array.set $i8 (local.get $a) (local.get $j) (i32.shr_u (i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37)) (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193))) (i32.const 7)))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $hash_i8 (param $a (ref null $i8)) (param $h i64) (result i64) (local $j i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get_u $i8 (local.get $a) (local.get $j)))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $new_i16 (param $n i32) (param $seed i32) (result (ref null $i16))
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i16))))
    (call $init_i16 (array.new_default $i16 (local.get $n)) (local.get $seed)))
  (func $init_i16 (param $a (ref $i16)) (param $seed i32) (result (ref $i16)) (local $j i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (array.set $i16 (local.get $a) (local.get $j) (i32.shr_u (i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37)) (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193))) (i32.const 7)))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $hash_i16 (param $a (ref null $i16)) (param $h i64) (result i64) (local $j i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get_u $i16 (local.get $a) (local.get $j)))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $new_i32 (param $n i32) (param $seed i32) (result (ref null $i32))
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i32))))
    (call $init_i32 (array.new_default $i32 (local.get $n)) (local.get $seed)))
  (func $init_i32 (param $a (ref $i32)) (param $seed i32) (result (ref $i32)) (local $j i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (local.get $j) (i32.shr_u (i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37)) (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193))) (i32.const 7)))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $hash_i32 (param $a (ref null $i32)) (param $h i64) (result i64) (local $j i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get $i32 (local.get $a) (local.get $j)))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $new_i64 (param $n i32) (param $seed i32) (result (ref null $i64))
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $i64))))
    (call $init_i64 (array.new_default $i64 (local.get $n)) (local.get $seed)))
  (func $init_i64 (param $a (ref $i64)) (param $seed i32) (result (ref $i64)) (local $j i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (array.set $i64 (local.get $a) (local.get $j) (i64.mul (i64.extend_i32_u (i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37)) (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193)))) (i64.const 0x100000001B3)))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $hash_i64 (param $a (ref null $i64)) (param $h i64) (result i64) (local $j i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (array.get $i64 (local.get $a) (local.get $j))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $new_f32 (param $n i32) (param $seed i32) (result (ref null $f32))
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $f32))))
    (call $init_f32 (array.new_default $f32 (local.get $n)) (local.get $seed)))
  (func $init_f32 (param $a (ref $f32)) (param $seed i32) (result (ref $f32)) (local $j i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (array.set $f32 (local.get $a) (local.get $j) (f32.convert_i32_s (i32.sub (i32.shr_u (i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37)) (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193))) (i32.const 20)) (i32.const 2048))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $hash_f32 (param $a (ref null $f32)) (param $h i64) (result i64) (local $j i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (i32.reinterpret_f32 (array.get $f32 (local.get $a) (local.get $j))))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $new_f64 (param $n i32) (param $seed i32) (result (ref null $f64))
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $f64))))
    (call $init_f64 (array.new_default $f64 (local.get $n)) (local.get $seed)))
  (func $init_f64 (param $a (ref $f64)) (param $seed i32) (result (ref $f64)) (local $j i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (array.set $f64 (local.get $a) (local.get $j) (f64.convert_i32_s (i32.sub (i32.shr_u (i32.add (i32.add (i32.mul (i32.mul (local.get $j) (local.get $j)) (i32.const 37)) (i32.mul (local.get $j) (i32.const 0x9E3779B1))) (i32.mul (local.get $seed) (i32.const 0x01000193))) (i32.const 20)) (i32.const 2048))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $hash_f64 (param $a (ref null $f64)) (param $h i64) (result i64) (local $j i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $j) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (i64.reinterpret_f64 (array.get $f64 (local.get $a) (local.get $j)))))
      (local.set $j (i32.add (local.get $j) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $copy_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $copy_i8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $inplace_i8 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "inplace_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $inplace_i8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $fill_i8 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (i32.const 5))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fill_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $fill_i8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sum_i8 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get_u $i8 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sum_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $sum_i8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $down_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "down_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $down_i8 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_1 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_1 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_1_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_1_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_3 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_3 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_3_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_3_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_16 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_16 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_16 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_16 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_16_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_16_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_16_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_16_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_16_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_16_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_17 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 17))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_17") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_17 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_17 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 17)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_17") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_17 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i8_17_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 17))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i8_17_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i8_17_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i8_17_dn (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 17)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i8_17_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i8_17_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $copy_i16 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (array.get_u $i16 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $copy_i16 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $inplace_i16 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (i32.add (array.get_u $i16 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "inplace_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $inplace_i16 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $fill_i16 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (i32.const 5))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fill_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $fill_i16 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sum_i16 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get_u $i16 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sum_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $sum_i16 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $down_i16 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (array.get_u $i16 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "down_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $down_i16 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_1 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_1 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_1_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_1_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_3 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_3 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_3_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_3_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_8 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_8 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_8_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_8_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_8_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_8_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_8_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_8_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_9 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_9") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_9 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_9 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_9") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_9 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i16_9_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i16_9_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i16_9_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i16_9_dn (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9)) (array.get_u $i16 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i16_9_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i16_9_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $copy_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $copy_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $inplace_i32 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "inplace_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $inplace_i32 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $fill_i32 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 5))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fill_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $fill_i32 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sum_i32 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sum_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $sum_i32 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $down_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 5)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "down_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $down_i32 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_1 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_1 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_1_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_1_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_3 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_3 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_3_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_3_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_4 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_4 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_4 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_4 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_4_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_4_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_4_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_4_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_4_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_4_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_5 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 5))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_5 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_5 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 5)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_5 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i32_5_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 5))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i32_5_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i32_5_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i32_5_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 5)) (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i32_5_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i32_5_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $copy_i64 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $b) (local.get $i) (i64.add (array.get $i64 (local.get $a) (local.get $i)) (i64.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy_i64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $copy_i64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $inplace_i64 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (i64.add (array.get $i64 (local.get $a) (local.get $i)) (i64.const 5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "inplace_i64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $inplace_i64 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $fill_i64 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (i64.const 5))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fill_i64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $fill_i64 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sum_i64 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i64.add (local.get $s) (array.get $i64 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sum_i64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $sum_i64 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $down_i64 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $b) (local.get $i) (i64.add (array.get $i64 (local.get $a) (local.get $i)) (i64.const 5)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "down_i64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $down_i64 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ahead_i64_1 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i64_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i64_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i64_1 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i64_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i64_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i64_1_dn (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i64_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i64_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i64_1_dn (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i64_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i64_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i64_2 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i64_2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i64_2 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i64_2 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i64_2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i64_2 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i64_2_dn (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 2))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i64_2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i64_2_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i64_2_dn (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i64_2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i64_2_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i64_3 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i64_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i64_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i64_3 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i64_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i64_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_i64_3_dn (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_i64_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_i64_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_i64_3_dn (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_i64_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_i64_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $copy_f32 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $b) (local.get $i) (f32.add (array.get $f32 (local.get $a) (local.get $i)) (f32.const 5.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy_f32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $copy_f32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $inplace_f32 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (f32.add (array.get $f32 (local.get $a) (local.get $i)) (f32.const 5.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "inplace_f32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $inplace_f32 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $fill_f32 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (f32.const 5.0))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fill_f32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $fill_f32 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sum_f32 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (f32.add (local.get $s) (array.get $f32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sum_f32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $sum_f32 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $down_f32 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $b) (local.get $i) (f32.add (array.get $f32 (local.get $a) (local.get $i)) (f32.const 5.0)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "down_f32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $down_f32 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_1 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_1 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_1_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_1_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_3 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_3 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_3_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_3_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_4 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 4))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_4 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_4 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 4)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_4 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_4_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 4))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_4_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_4_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_4_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 4)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_4_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_4_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_5 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 5))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_5 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_5 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 5)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_5 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f32_5_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 5))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f32_5_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f32_5_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f32_5_dn (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 5)) (array.get $f32 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f32_5_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f32_5_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $copy_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 5.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "copy_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $copy_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $inplace_f64 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 5.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "inplace_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $inplace_f64 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $fill_f64 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (f64.const 5.0))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "fill_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $fill_f64 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sum_f64 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (f64.add (local.get $s) (array.get $f64 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sum_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $sum_f64 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $down_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 5.0)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "down_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $down_f64 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ahead_f64_1 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f64_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f64_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f64_1 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f64_1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f64_1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f64_1_dn (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f64_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f64_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f64_1_dn (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f64_1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f64_1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f64_2 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f64_2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f64_2 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f64_2 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f64_2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f64_2 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f64_2_dn (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f64_2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f64_2_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f64_2_dn (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f64_2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f64_2_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f64_3 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f64_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f64_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f64_3 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f64_3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f64_3 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_f64_3_dn (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (local.get $i) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_f64_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_f64_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $behind_f64_3_dn (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "behind_f64_3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $behind_f64_3_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $signed_i8 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get_s $i8 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "signed_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $signed_i8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sget_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_s $i8 (local.get $a) (local.get $i)) (array.get_s $i8 (local.get $b) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sget_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $sget_i8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $signed_i16 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get_s $i16 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "signed_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $signed_i16 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sget_i16 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (array.get_s $i16 (local.get $a) (local.get $i)) (array.get_s $i16 (local.get $b) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sget_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $sget_i16 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meet_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meet_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meet_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $part_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "part_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $part_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meets_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 3)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meets_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meets_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $parts_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 4)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "parts_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $parts_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meet_i32_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3))) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meet_i32_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meet_i32_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $part_i32_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4))) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "part_i32_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $part_i32_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meets_i32_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 3)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meets_i32_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meets_i32_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $parts_i32_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 4)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "parts_i32_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $parts_i32_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meet_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (f64.const 1.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meet_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meet_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $part_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2))) (f64.const 1.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "part_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $part_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meets_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (i32.add (local.get $i) (i32.const 1)) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 1.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meets_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meets_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $parts_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (i32.add (local.get $i) (i32.const 2)) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 1.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "parts_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $parts_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meet_f64_dn (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (f64.const 1.0)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meet_f64_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meet_f64_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $part_f64_dn (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2))) (f64.const 1.0)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "part_f64_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $part_f64_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meets_f64_dn (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (i32.add (local.get $i) (i32.const 1)) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 1.0)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meets_f64_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meets_f64_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $parts_f64_dn (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (i32.add (local.get $i) (i32.const 2)) (f64.add (array.get $f64 (local.get $a) (local.get $i)) (f64.const 1.0)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "parts_f64_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $parts_f64_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meet_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 15))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meet_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meet_i8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $part_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "part_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $part_i8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meets_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (i32.add (local.get $i) (i32.const 15)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meets_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meets_i8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $parts_i8 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (i32.add (local.get $i) (i32.const 16)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "parts_i8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $parts_i8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meet_i8_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 15))) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meet_i8_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meet_i8_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $part_i8_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16))) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "part_i8_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $part_i8_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $meets_i8_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (i32.add (local.get $i) (i32.const 15)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "meets_i8_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $meets_i8_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $parts_i8_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $b) (i32.add (local.get $i) (i32.const 16)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "parts_i8_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $parts_i8_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $store_first (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (i32.const 9))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "store_first") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $store_first (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $load_first (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)))))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (i32.const 9))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "load_first") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $load_first (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $both_ahead (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 2)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "both_ahead") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $both_ahead (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ahead_and_at (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ahead_and_at") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $ahead_and_at (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $prefix (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "prefix") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $prefix (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $pair_ahead (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "pair_ahead") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $pair_ahead (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $pair_cross (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "pair_cross") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $pair_cross (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $odd_ahead (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "odd_ahead") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $odd_ahead (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $mem_ahead (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (i32.load (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "mem_ahead") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $mem_ahead (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_mem (local.get $h)))
    (local.get $h))
  (func $mem_behind (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (i32.store (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (i32.load (i32.shl (local.get $i) (i32.const 2))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "mem_behind") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $mem_behind (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_mem (local.get $h)))
    (local.get $h))
  (func $mem_part (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (local.get $i))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.load (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get $i32 (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "mem_part") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $mem_part (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_mem (local.get $h)))
    (local.get $h))
  (func $mem_part_first (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.load (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get $i32 (local.get $a) (local.get $i)))))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (local.get $i))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "mem_part_first") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $mem_part_first (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_mem (local.get $h)))
    (local.get $h))
  (func $mem_store_first (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (i32.store (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 8)) (i32.const 3))
      (i32.store (i32.shl (local.get $i) (i32.const 2)) (i32.load (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 8))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "mem_store_first") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $mem_store_first (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_mem (local.get $h)))
    (local.get $h))
  (func $near1 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "near1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $near1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearb1 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearb1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearb1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearp1 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearp1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearp1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $near2 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 2)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "near2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $near2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearb2 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 2))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearb2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearb2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearp2 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearp2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearp2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $near4 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 4)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "near4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $near4 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearb4 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearb4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearb4 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearp4 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearp4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearp4 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $near5 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 5)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "near5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $near5 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearb5 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 5))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearb5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearb5 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearp5 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearp5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearp5 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $near8 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 8)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "near8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $near8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearb8 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 8))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearb8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearb8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearp8 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearp8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearp8 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $near40 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const 40)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "near40") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $near40 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearb40 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 40))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearb40") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearb40 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $nearp40 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "nearp40") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $nearp40 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $three (param $a (ref null $i16)) (param $b (ref null $i16)) (param $c (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $c) (local.get $i) (i32.add (array.get_u $i16 (local.get $a) (local.get $i)) (array.get_u $i16 (local.get $b) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "three") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $c (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i16)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i16 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $three (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $beside (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i32 (local.get $b) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "beside") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $beside (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $beside_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i32 (local.get $b) (local.get $i))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "beside_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $beside_dn (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $beside_get (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $c))))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "beside_get") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $beside_get (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $beside_set (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $c))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $c) (local.get $i)))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $c) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "beside_set") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $beside_set (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $touch_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (local.get $p))) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "touch_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $touch_i32 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $touch_i64 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i64 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i64 (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i64.add (array.get $i64 (local.get $a) (i32.add (local.get $i) (local.get $p))) (i64.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "touch_i64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $touch_i64 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $touch_i16 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i16 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (array.set $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (local.get $p))) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "touch_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $touch_i16 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $wraps (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.add (local.get $i) (local.get $p)) (i32.add (array.get $i32 (local.get $a) (i32.add (local.get $i) (local.get $p))) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "wraps") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $wraps (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $wraps_k (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 8)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "wraps_k") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $wraps_k (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $wide (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i64) (param $e i64) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i64.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.wrap_i64 (local.get $i)) (i32.add (array.get $i32 (local.get $a) (i32.wrap_i64 (local.get $i))) (i32.const 1)))
      (local.set $i (i64.add (local.get $i) (i64.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (local.get $i) (i64.const 31))))
  (func (export "wide") (param $i i64) (param $n i64) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $wide (local.get $a) (local.get $b) (local.get $i) (i64.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $far (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 70000))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "far") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $far (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $too_far (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i64.add (local.get $s) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 67108872)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "too_far") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $too_far (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $turn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $a) (i32.mul (local.get $i) (i32.const 1073741825))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "turn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $turn (local.get $a) (local.get $i) (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 4)))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $steps (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (local.get $i) (i32.const 7))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (i32.const 8))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "steps") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $steps (local.get $a) (local.get $i) (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 2)))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ways2 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $b) (local.get $i) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ways2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ways2st (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways2st") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ways2st (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ways2dn (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $b) (local.get $i) (i64.sub (array.get $i64 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways2dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ways2dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ways3 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))))
      (array.set $i8 (local.get $b) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ways3 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ways4 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (i32.add (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.add (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ways4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ways4 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (array.set $f32 (local.get $b) (local.get $i) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_f32 (array.new_default $f32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_f32 (array.new_default $f32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2_1 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (array.set $f32 (local.get $b) (local.get $i) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2_1") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $i (i32.const 1))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 46))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_f32 (array.new_default $f32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_f32 (array.new_default $f32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2_1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s2 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $f32 (local.get $b) (local.get $i) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2_dn (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (array.set $f32 (local.get $b) (local.get $i) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_f32 (array.new_default $f32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_f32 (array.new_default $f32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s2_dn (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $f32 (local.get $b) (local.get $i) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s2_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2st (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2st") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 45))
    (local.set $lb (i32.const 90))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2st (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s2st (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2st") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s2st (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2st_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2st_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 45))
    (local.set $lb (i32.const 90))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2st_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s2st_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (local.get $i)))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2st_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s2st_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2st1 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2st1") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 40))
    (local.set $la (i32.const 45))
    (local.set $lb (i32.const 83))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i8 (array.new_default $i8 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i8 (array.new_default $i8 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2st1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s2st1 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.len (local.get $b))))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2st1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s2st1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2st1_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 40)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2st1_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $i (i32.const 39))
    (local.set $n (i32.const 40))
    (local.set $la (i32.const 45))
    (local.set $lb (i32.const 83))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i8 (array.new_default $i8 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i8 (array.new_default $i8 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k2st1_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s2st1_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.len (local.get $b))))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2st1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s2st1_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2pair (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.sub (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2pair") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k2pair (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s2pair (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.sub (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2pair") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s2pair (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k2pair_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.sub (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2pair_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k2pair_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s2pair_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.add (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.sub (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2pair_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s2pair_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k3 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))))
      (array.set $i8 (local.get $b) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k3") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 50))
    (local.set $la (i32.const 150))
    (local.set $lb (i32.const 50))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i8 (array.new_default $i8 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i8 (array.new_default $i8 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k3 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s3 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.mul (local.get $i) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))))
      (array.set $i8 (local.get $b) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s3 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k3_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))))
      (array.set $i8 (local.get $b) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 50)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k3_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $i (i32.const 49))
    (local.set $n (i32.const 50))
    (local.set $la (i32.const 150))
    (local.set $lb (i32.const 50))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i8 (array.new_default $i8 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i8 (array.new_default $i8 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k3_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s3_dn (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.mul (local.get $i) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (local.set $s (i32.add (local.get $s) (i32.add (i32.add (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))))
      (array.set $i8 (local.get $b) (local.get $i) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s3_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s3_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k4 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (i32.add (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.add (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k4") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 40))
    (local.set $la (i32.const 160))
    (local.set $lb (i32.const 40))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i16 (array.new_default $i16 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i16 (array.new_default $i16 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k4 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s4 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (i32.add (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.add (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s4 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k4_dn (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (i32.add (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.add (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 40)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k4_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $i (i32.const 39))
    (local.set $n (i32.const 40))
    (local.set $la (i32.const 160))
    (local.set $lb (i32.const 40))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i16 (array.new_default $i16 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i16 (array.new_default $i16 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k4_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s4_dn (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i16 (local.get $b) (local.get $i) (i32.add (i32.add (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i32.add (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s4_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s4_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k2of1 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2of1") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k2of1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s2of1 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2of1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s2of1 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k2of1_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k2of1_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k2of1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s2of1_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s2of1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s2of1_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_ahead (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ahead") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_ahead (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_ahead (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ahead") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_ahead (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_ahead_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 44)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ahead_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 43))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_ahead_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_ahead_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ahead_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_ahead_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_cross (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_cross") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_cross (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_cross (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_cross") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_cross (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_cross_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 44)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_cross_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 43))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_cross_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_cross_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_cross_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_cross_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_odd (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_odd") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 43))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_odd (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_odd (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_odd") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_odd (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_odd_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 43)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_odd_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 42))
    (local.set $n (i32.const 43))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_odd_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_odd_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_odd_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_odd_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_behind (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_behind") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_behind (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_behind (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_behind") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_behind (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_behind_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 44)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_behind_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 43))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_behind_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_behind_dn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_behind_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_behind_dn (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_same (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_same") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const -2))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_same (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_same (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_same") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_same (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_same_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 44)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_same_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 43))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const -2))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_same_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_same_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_same_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_same_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_turn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $a) (i32.mul (local.get $i) (i32.const 1073741825))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_turn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 20))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 0))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $h (call $k_turn (local.get $a) (local.get $i) (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 4)))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $s_turn (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.mul (local.get $i) (i32.const 1073741825)) (array.len (local.get $a))))
      (local.set $s (i32.add (local.get $s) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $a) (i32.mul (local.get $i) (i32.const 1073741825))))))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_turn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $s_turn (local.get $a) (local.get $i) (i32.add (local.get $i) (i32.mul (local.get $n) (i32.const 4)))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $k_neg (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (local.get $i) (array.get $i32 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const -1)) (i32.const 89))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_neg") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 90))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 90))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_neg (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_neg_1 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (local.get $i) (array.get $i32 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const -1)) (i32.const 89))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_neg_1") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 90))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const -2))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_neg_1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_neg (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const -1)) (i32.const 89)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (local.get $i) (array.get $i32 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const -1)) (i32.const 89))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_neg") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_neg (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_swap (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_swap") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 90))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_swap (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_swap_1 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_swap_1") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const -2))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_swap_1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_swap (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_swap") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_swap (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_swap_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_swap_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 90))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_swap_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_swap_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_swap_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_swap_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_again (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.const 9))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 8))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (i32.const 5))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 6))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_again") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 88))
    (local.set $lc (i32.const 44))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $init_i32 (array.new_default $i32 (local.get $lc)) (i32.const 3)))))
    (local.set $h (call $k_again (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $k_again_1 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.const 9))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 8))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (i32.const 5))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 6))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_again_1") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const -2))
    (local.set $lc (i32.const 44))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $init_i32 (array.new_default $i32 (local.get $lc)) (i32.const 3)))))
    (local.set $h (call $k_again_1 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $s_again (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $c))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.const 9))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 8))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (i32.const 5))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 6))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_again") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $s_again (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $k_again_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.const 9))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 8))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (i32.const 5))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 6))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 44)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_again_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 43))
    (local.set $n (i32.const 44))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 88))
    (local.set $lc (i32.const 44))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $init_i32 (array.new_default $i32 (local.get $lc)) (i32.const 3)))))
    (local.set $h (call $k_again_dn (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $s_again_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $c))))
      (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.const 9))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 8))
      (array.set $i32 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (i32.const 5))
      (array.set $i32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 6))
      (array.set $i32 (local.get $c) (local.get $i) (i32.sub (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_again_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $s_again_dn (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $k_ifs_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ifs_i32") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_ifs_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_ifs_i32 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ifs_i32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_ifs_i32 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_ifs_i32_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ifs_i32_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i32 (array.new_default $i32 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i32 (array.new_default $i32 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_ifs_i32_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_ifs_i32_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get $i32 (local.get $b) (local.get $i)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ifs_i32_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_ifs_i32_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_ifs_i16 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ifs_i16") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i16 (array.new_default $i16 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i16 (array.new_default $i16 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_ifs_i16 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_ifs_i16 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ifs_i16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_ifs_i16 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_ifs_i16_dn (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ifs_i16_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_i16 (array.new_default $i16 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_i16 (array.new_default $i16 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_ifs_i16_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_ifs_i16_dn (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (if (i32.gt_s (array.get_u $i16 (local.get $b) (local.get $i)) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ifs_i16_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_ifs_i16_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_ifs_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (if (f64.lt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (if (f64.gt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ifs_f64") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $i (i32.const 0))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_f64 (array.new_default $f64 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_f64 (array.new_default $f64 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_ifs_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_ifs_f64 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (if (f64.lt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (if (f64.gt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ifs_f64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_ifs_f64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $k_ifs_f64_dn (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (if (f64.lt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (if (f64.gt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_u (local.get $i) (i32.const 45)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "k_ifs_f64_dn") (result i64) (local $i i32) (local $n i32) (local $la i32) (local $lb i32) (local $lc i32) (local $p i32)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $i (i32.const 44))
    (local.set $n (i32.const 45))
    (local.set $la (i32.const 90))
    (local.set $lb (i32.const 45))
    (local.set $lc (i32.const 0))
    (local.set $p (i32.const 0))
    (local.set $a (call $init_f64 (array.new_default $f64 (local.get $la)) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $init_f64 (array.new_default $f64 (local.get $lb)) (i32.const 2)))))
    (local.set $h (call $k_ifs_f64_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_ifs_f64_dn (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (if (f64.lt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (if (f64.gt (array.get $f64 (local.get $b) (local.get $i)) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))) (then
        (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.get $f64 (local.get $b) (local.get $i)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_ifs_f64_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_ifs_f64_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_base (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (local.get $i) (i32.mul (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_base") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_base (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_bases (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (local.get $i) (i32.mul (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p))) (array.get $i32 (local.get $a) (i32.add (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_bases") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_bases (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $s_bases_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (param $p i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (local.get $i) (i32.mul (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p))) (array.get $i32 (local.get $a) (i32.add (i32.add (i32.shl (local.get $i) (i32.const 1)) (local.get $p)) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "s_bases_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $s_bases_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p)))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $half (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "half") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $half (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $quad (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 2)) (f32.mul (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (f32.const 0.0)))
      (array.set $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)) (f32.mul (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1))) (f32.const 0.5)))
      (array.set $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (f32.mul (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (f32.const 1.0)))
      (array.set $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (f32.mul (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (f32.const 1.5)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "quad") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $quad (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $if_store (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (if (i32.gt_s (array.get $i32 (local.get $a) (local.get $i)) (i32.const 16777216)) (then
        (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "if_store") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $if_store (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $if_never (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (if (i32.gt_s (array.get $i32 (local.get $a) (local.get $i)) (i32.const 134217727)) (then
        (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "if_never") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $if_never (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $if_never_dn (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (if (i32.gt_s (array.get $i32 (local.get $a) (local.get $i)) (i32.const 134217727)) (then
        (array.set $i32 (local.get $b) (i32.add (local.get $i) (i32.const -45)) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "if_never_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $if_never_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $if_same (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (if (i32.gt_s (array.get $i32 (local.get $a) (local.get $i)) (i32.const 16777216)) (then
        (array.set $i32 (local.get $a) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "if_same") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $if_same (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $if_both (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.const 1))
      (if (i32.gt_s (array.get $i32 (local.get $a) (local.get $i)) (i32.const 16777216)) (then
        (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "if_both") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $if_both (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $if_below (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (if (f64.lt (array.get $f64 (local.get $a) (local.get $i)) (f64.const 0.0)) (then
        (array.set $f64 (local.get $a) (local.get $i) (f64.const 0.0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "if_below") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $if_below (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $sel (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (select (array.get $i32 (local.get $a) (local.get $i)) (i32.const 3) (i32.gt_s (array.get $i32 (local.get $a) (local.get $i)) (i32.const 16777216))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "sel") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $sel (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $largest (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $x (array.get $i32 (local.get $a) (local.get $i)))
      (local.set $s (i32.sub (local.get $s) (i32.const 0)))
      (if (i32.gt_s (local.get $x) (local.get $s)) (then
        (local.set $s (i32.xor (local.get $s) (i32.xor (local.get $x) (local.get $s))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "largest") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $largest (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $from_mem (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $a) (local.get $i) (i32.load (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 16))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "from_mem") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $from_mem (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $to_mem (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (i32.store8 (local.get $i) (i32.add (array.get_u $i8 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "to_mem") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $to_mem (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_mem (local.get $h)))
    (local.get $h))
  (func $top_copy (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "top_copy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $top_copy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $top_axpy (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $b) (local.get $i)) (f64.mul (array.get $f64 (local.get $a) (local.get $i)) (f64.const 0.5))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "top_axpy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $top_axpy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $top_dot (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (local.set $s (i32.add (local.get $s) (i32.mul (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "top_dot") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $top_dot (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $top_fill (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (local.get $i) (i32.const 1))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "top_fill") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $top_fill (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $bottom_copy (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "bottom_copy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $bottom_copy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $bottom_axpy (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $b) (local.get $i)) (f64.mul (array.get $f64 (local.get $a) (local.get $i)) (f64.const 0.5))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "bottom_axpy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $bottom_axpy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $bottom_dot (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (i32.mul (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "bottom_dot") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $bottom_dot (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $bottom_fill (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $a) (local.get $i) (i32.const 1))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "bottom_fill") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $bottom_fill (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $ne_copy (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (i32.const 1)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ne_copy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ne_copy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ne_axpy (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (array.set $f64 (local.get $b) (local.get $i) (f64.add (array.get $f64 (local.get $b) (local.get $i)) (f64.mul (array.get $f64 (local.get $a) (local.get $i)) (f64.const 0.5))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ne_axpy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ne_axpy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ne_dot (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (local.set $s (i32.add (local.get $s) (i32.mul (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $b) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ne_dot") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $ne_dot (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $ne_fill (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $a) (local.get $i) (i32.const 1))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "ne_fill") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $ne_fill (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd0 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $f64 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd0") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd0 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd1 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 32))) (i32.const 158)) (then
        (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 17)) (i32.add (i32.add (array.get_u $i8 (local.get $b) (i32.shl (local.get $i) (i32.const 1))) (array.get_u $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 17)))) (i32.sub (array.get_u $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16))) (array.get_u $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16))))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd1 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd2 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (array.set $i64 (local.get $b) (i32.add (local.get $i) (i32.const 4)) (i64.mul (i64.sub (array.get $i64 (local.get $a) (local.get $i)) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1)))) (i64.sub (i64.const 5) (array.get $i64 (local.get $b) (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd3 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (f32.add (f32.sub (f32.const 1.0) (array.get $f32 (local.get $b) (i32.add (local.get $i) (i32.const 1)))) (f32.add (array.get $f32 (local.get $a) (local.get $i)) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 1))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd3") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd3 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd4 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $s (i64.or (local.get $s) (array.get $i64 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd4") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd4 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd5 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (if (f32.ge (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (f32.const 43.0)) (then
        (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)) (f32.sub (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8))) (f32.sub (f32.const 8.0) (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd5") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd5 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd6 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 16)) (i32.and (i32.or (i32.const 3) (i32.const 7)) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))))
      (array.set $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 17)) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))
      (array.set $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 18)) (i32.xor (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (i32.sub (i32.const 1) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 16))))))
      (local.set $s (i32.xor (local.get $s) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 3)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd6") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd6 (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd7 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (i32.add (i32.or (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (i32.const 5)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd7") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd7 (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd8 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (f64.const 6.0))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd8") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd8 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd9 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i16 (local.get $a) (local.get $i) (i32.and (i32.or (array.get_u $i16 (local.get $b) (i32.add (local.get $i) (i32.const 3))) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1)))) (i32.or (array.get_u $i16 (local.get $a) (local.get $i)) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (local.set $s (i32.or (local.get $s) (array.get_u $i16 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd9") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd9 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd10 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 8)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 8)) (array.len (local.get $b))))
      (array.set $f32 (local.get $a) (i32.add (local.get $i) (i32.const 8)) (f32.sub (f32.add (array.get $f32 (local.get $b) (i32.add (local.get $i) (i32.const 8))) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 1)))) (f32.sub (f32.const 6.0) (f32.const 8.0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd10") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd10 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd11 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $i64 (local.get $a) (local.get $i)))
      (local.set $s (i64.add (local.get $s) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd11") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd11 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd12 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 16)) (array.len (local.get $a))))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16)) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd12") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd12 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd13 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $b))))
      (array.set $f32 (local.get $b) (i32.add (local.get $i) (i32.const 2)) (f32.sub (array.get $f32 (local.get $a) (local.get $i)) (f32.const 3.0)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd13") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd13 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd14 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $c (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (if (i64.ne (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (i64.const 73)) (then
        (array.set $i64 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (i64.or (i64.or (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)))) (i64.const 8)))
        (array.set $i64 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (i64.add (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))))
        (array.set $i64 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (i64.add (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (array.get $i64 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)))))
        (array.set $i64 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))))
        (local.set $s (i64.add (local.get $s) (array.get $i64 (local.get $c) (i32.shl (local.get $i) (i32.const 2)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd14") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $c (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i64)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i64 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd14 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd15 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)) (array.len (local.get $b))))
      (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.get $f32 (local.get $b) (i32.shl (local.get $i) (i32.const 1))))
      (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (f32.add (array.get $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8))) (f32.add (f32.const 4.0) (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd15") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd15 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd16 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $b))))
      (array.set $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (i64.add (i64.or (i64.const 3) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))) (i64.mul (i64.const 7) (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd16") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd16 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd17 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (if (i64.lt_s (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (i64.const 35)) (then
        (array.set $i64 (local.get $b) (i32.shl (local.get $i) (i32.const 2)) (i64.or (i64.add (i64.const 4) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)))) (i64.sub (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4))))))
        (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)) (array.get $i64 (local.get $a) (i32.shl (local.get $i) (i32.const 2))))
        (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (i64.and (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)))))
        (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (i64.add (i64.add (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)))) (i64.const 6)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd17") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd17 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd18 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $s (i32.or (local.get $s) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 32)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd18") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd18 (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd19 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $c (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 8)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 9)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 16)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 8)) (array.len (local.get $c))))
      (array.set $i16 (local.get $c) (i32.add (local.get $i) (i32.const 8)) (i32.add (i32.xor (array.get_u $i16 (local.get $b) (i32.add (local.get $i) (i32.const 16))) (array.get_u $i16 (local.get $c) (local.get $i))) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8)))))
      (local.set $s (i32.or (local.get $s) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd19") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $c (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i16)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i16 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd19 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd20 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 16)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $b))))
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (i32.xor (array.get_u $i8 (local.get $b) (i32.add (local.get $i) (i32.const 16))) (i32.mul (array.get_u $i8 (local.get $b) (local.get $i)) (i32.const 6))))
      (local.set $s (i32.or (local.get $s) (array.get_u $i8 (local.get $b) (i32.add (local.get $i) (i32.const 2)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd20") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd20 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd21 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (local.get $i) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd21") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd21 (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd22 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (array.set $i64 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (i64.const 6))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd22") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd22 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd23 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (if (f64.lt (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))) (f64.const 164.0)) (then
        (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4)) (f64.add (f64.sub (array.get $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (f64.const 4.0)) (f64.sub (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))))
        (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 5)) (f64.add (f64.sub (array.get $f64 (local.get $b) (i32.shl (local.get $i) (i32.const 1))) (array.get $f64 (local.get $b) (i32.shl (local.get $i) (i32.const 1)))) (f64.sub (array.get $f64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd23") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd23 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd24 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.mul (local.get $i) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 8)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 5)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 6)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 7)) (array.len (local.get $b))))
      (array.set $i32 (local.get $b) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 5)) (i32.add (array.get $i32 (local.get $b) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))) (i32.add (array.get $i32 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (i32.const 6))))
      (array.set $i32 (local.get $b) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 6)) (i32.add (i32.and (array.get $i32 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 8))) (array.get $i32 (local.get $b) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)))) (i32.mul (i32.const 2) (array.get $i32 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 3))))))
      (array.set $i32 (local.get $b) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 7)) (array.get $i32 (local.get $b) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd24") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd24 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd25 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.ge_s (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16))) (i32.const 45)) (then
        (array.set $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.and (array.get_u $i16 (local.get $b) (i32.shl (local.get $i) (i32.const 1))) (i32.const 6)))
        (local.set $s (i32.or (local.get $s) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd25") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd25 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd26 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $a) (local.get $i) (array.get_u $i8 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd26") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd26 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd27 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd27") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd27 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd28 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (if (i32.lt_s (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8))) (i32.const 165)) (then
        (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9))))
        (local.set $s (i32.or (local.get $s) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 1)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd28") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd28 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd29 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $c (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $c))))
      (array.set $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (i32.mul (i32.xor (i32.const 8) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16)))) (i32.and (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))))
      (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.sub (array.get_u $i16 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (i32.and (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))) (i32.const 6))))
      (local.set $s (i32.xor (local.get $s) (array.get_u $i16 (local.get $b) (i32.shl (local.get $i) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd29") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $c (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i16)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i16 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd29 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd30 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (i64.const 3))
      (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (i64.add (i64.mul (array.get $i64 (local.get $b) (i32.shl (local.get $i) (i32.const 2))) (array.get $i64 (local.get $a) (i32.shl (local.get $i) (i32.const 2)))) (i64.sub (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (i64.const 7))))
      (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (i64.or (i64.and (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)))))
      (array.set $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 6)) (i64.or (i64.mul (array.get $i64 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (i64.or (array.get $i64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))))))
      (local.set $s (i64.or (local.get $s) (array.get $i64 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd30") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd30 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd31 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (f32.sub (array.get $f32 (local.get $b) (i32.shl (local.get $i) (i32.const 1))) (f32.add (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))))))
      (array.set $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (f32.sub (array.get $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 4))) (f32.add (array.get $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (f32.const 3.0))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd31") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd31 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd32 (param $a (ref null $i64)) (param $b (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 4)) (array.len (local.get $b))))
      (array.set $i64 (local.get $b) (i32.add (local.get $i) (i32.const 3)) (i64.sub (i64.or (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 1)))) (i64.mul (array.get $i64 (local.get $a) (local.get $i)) (array.get $i64 (local.get $b) (i32.add (local.get $i) (i32.const 4))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd32") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $b (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd32 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd33 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (if (i64.ge_s (array.get $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 3))) (i64.const 147)) (then
        (array.set $i64 (local.get $a) (i32.mul (local.get $i) (i32.const 3)) (i64.or (array.get $i64 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (i64.and (array.get $i64 (local.get $a) (i32.mul (local.get $i) (i32.const 3))) (array.get $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 4))))))
        (array.set $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)) (array.get $i64 (local.get $a) (i32.mul (local.get $i) (i32.const 3))))
        (array.set $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)) (i64.add (i64.add (array.get $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2))) (array.get $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)))) (i64.add (array.get $i64 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 4))) (i64.const 6))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd33") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd33 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd34 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (if (f32.lt (array.get $f32 (local.get $a) (local.get $i)) (f32.const 138.0)) (then
        (array.set $f32 (local.get $a) (local.get $i) (f32.sub (f32.const 6.0) (f32.sub (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 8))) (array.get $f32 (local.get $a) (local.get $i)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd34") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd34 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd35 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $c (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.ne (array.get_u $i16 (local.get $c) (i32.shl (local.get $i) (i32.const 2))) (i32.const 22)) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 9)) (i32.and (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 9))) (i32.mul (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1))) (array.get_u $i16 (local.get $c) (i32.shl (local.get $i) (i32.const 2))))))
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 10)) (array.get_u $i16 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))))
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 11)) (i32.const 3))
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 12)) (array.get_u $i16 (local.get $c) (i32.shl (local.get $i) (i32.const 2))))
        (local.set $s (i32.add (local.get $s) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 9)))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd35") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $c (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i16)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i16 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd35 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd36 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.ne (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))) (i32.const 4)) (then
        (array.set $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))))
        (array.set $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (i32.or (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 2))) (i32.mul (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 9))))))
        (array.set $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 16))))
        (array.set $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (i32.and (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 9))) (i32.and (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 8))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 9))))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd36") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd36 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd37 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 32)) (array.len (local.get $b))))
      (array.set $i8 (local.get $b) (i32.shl (local.get $i) (i32.const 1)) (i32.sub (i32.sub (i32.const 2) (i32.const 4)) (i32.or (array.get_u $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get_u $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 32))))))
      (array.set $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (i32.const 6))
      (local.set $s (i32.xor (local.get $s) (array.get_u $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 16)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd37") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd37 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd38 (param $a (ref null $f64)) (param $b (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (array.set $f64 (local.get $b) (local.get $i) (f64.sub (f64.sub (array.get $f64 (local.get $b) (i32.add (local.get $i) (i32.const 2))) (array.get $f64 (local.get $b) (i32.add (local.get $i) (i32.const 3)))) (f64.add (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3))) (array.get $f64 (local.get $a) (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd38") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $b (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f64)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f64 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd38 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f64 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd39 (param $a (ref null $f64)) (param $i i32) (param $e i32) (result i64) (local $s f64) (local $x f64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f64 (local.get $a) (i32.shl (local.get $i) (i32.const 1)) (f64.add (f64.add (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)))) (f64.sub (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (array.get $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))))
      (array.set $f64 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1)) (f64.const 4.0))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.reinterpret_f64 (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd39") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f64)) (local $h i64)
    (local.set $a (call $new_f64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd39 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd40 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $c (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.len (local.get $c))))
      (array.set $f32 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (f32.add (f32.add (array.get $f32 (local.get $c) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1)))) (f32.sub (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd40") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $c (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $f32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_f32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd40 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd41 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $c (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 17)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 32)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 6)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 2)) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 16)) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 17)) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 32)) (array.len (local.get $c))))
      (array.set $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (i32.sub (array.get_u $i8 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 17))) (i32.and (i32.const 4) (array.get_u $i8 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 17))))))
      (array.set $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (i32.sub (array.get_u $i8 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 32))) (i32.mul (array.get_u $i8 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 17))) (array.get_u $i8 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))))))
      (array.set $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (i32.xor (array.get_u $i8 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 16))) (i32.xor (array.get_u $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 17))) (array.get_u $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 32))))))
      (array.set $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 6)) (i32.xor (array.get_u $i8 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (i32.add (array.get_u $i8 (local.get $c) (i32.shl (local.get $i) (i32.const 2))) (array.get_u $i8 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd41") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $c (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i8)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i8 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd41 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd42 (param $a (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.ne (array.get_u $i16 (local.get $a) (local.get $i)) (i32.const 160)) (then
        (array.set $i16 (local.get $a) (local.get $i) (array.get_u $i16 (local.get $a) (local.get $i)))
        (local.set $s (i32.xor (local.get $s) (array.get_u $i16 (local.get $a) (local.get $i))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd42") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd42 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd43 (param $a (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3)) (i32.xor (i32.xor (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 3))) (i32.const 2)) (i32.or (i32.const 1) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 32))))))
      (array.set $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 17))))
      (array.set $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 2)) (i32.xor (i32.or (i32.const 7) (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 32)))) (i32.or (array.get_u $i8 (local.get $a) (i32.add (i32.mul (local.get $i) (i32.const 3)) (i32.const 1))) (array.get_u $i8 (local.get $a) (i32.mul (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd43") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd43 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd44 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $c (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 2)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 6)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 7)) (array.len (local.get $b))))
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 2)) (array.len (local.get $c))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (array.len (local.get $c))))
      (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 4)) (f32.sub (f32.add (array.get $f32 (local.get $c) (i32.shl (local.get $i) (i32.const 2))) (f32.const 3.0)) (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 2)))))
      (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 5)) (array.get $f32 (local.get $a) (i32.shl (local.get $i) (i32.const 2))))
      (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 6)) (f32.sub (f32.add (array.get $f32 (local.get $c) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)))) (f32.sub (f32.const 7.0) (array.get $f32 (local.get $b) (i32.shl (local.get $i) (i32.const 2))))))
      (array.set $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 7)) (f32.sub (f32.add (array.get $f32 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 1)))) (f32.add (array.get $f32 (local.get $b) (i32.shl (local.get $i) (i32.const 2))) (array.get $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 2))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd44") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $c (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $f32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_f32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd44 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd45 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $c (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3)) (i32.mul (i32.or (array.get $i32 (local.get $c) (i32.add (local.get $i) (i32.const 5))) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 8)))) (i32.xor (i32.const 4) (array.get $i32 (local.get $c) (i32.add (local.get $i) (i32.const 3))))))
      (local.set $s (i32.or (local.get $s) (array.get $i32 (local.get $b) (i32.add (local.get $i) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd45") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $c (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i32)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i32 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd45 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd46 (param $a (ref null $i64)) (param $i i32) (param $e i32) (result i64) (local $s i64) (local $x i64)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $i64 (local.get $a) (local.get $i) (i64.const 8))
      (local.set $s (i64.add (local.get $s) (array.get $i64 (local.get $a) (i32.add (local.get $i) (i32.const 3)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (local.get $s) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd46") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i64)) (local $h i64)
    (local.set $a (call $new_i64 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd46 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i64 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd47 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 8)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 8)) (i32.mul (i32.const 7) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 8)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd47") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd47 (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd48 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (array.set $f32 (local.get $a) (local.get $i) (f32.sub (f32.sub (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 3))) (array.get $f32 (local.get $b) (i32.add (local.get $i) (i32.const 4)))) (array.get $f32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd48") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd48 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd49 (param $a (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 2)) (i32.const 3)) (f32.const 5.0))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd49") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd49 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd50 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $c (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (i32.const 116)) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)) (i32.mul (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (i32.sub (array.get_u $i16 (local.get $b) (i32.shl (local.get $i) (i32.const 1))) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))))
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 9)) (i32.sub (i32.add (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 1))) (array.get_u $i16 (local.get $c) (i32.shl (local.get $i) (i32.const 1)))) (i32.or (i32.const 6) (i32.const 8))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd50") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $c (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $c (if (result (ref null $i16)) (i32.eq (local.get $lc) (i32.const -2)) (then (local.get $b)) (else (call $new_i16 (local.get $lc) (i32.const 3)))))
    (local.set $h (call $rnd50 (local.get $a) (local.get $b) (local.get $c) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $c) (local.get $h)))
    (local.get $h))
  (func $rnd51 (param $a (ref null $i32)) (param $b (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get $i32 (local.get $b) (i32.add (local.get $i) (i32.const 3))) (i32.const 85)) (then
        (array.set $i32 (local.get $b) (local.get $i) (i32.xor (i32.mul (i32.const 7) (array.get $i32 (local.get $b) (local.get $i))) (i32.sub (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 3))) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 8))))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd51") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $b (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd51 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd52 (param $a (ref null $i8)) (param $b (ref null $i8)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16)) (i32.sub (i32.add (array.get_u $i8 (local.get $b) (i32.add (local.get $i) (i32.const 3))) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 16)))) (array.get_u $i8 (local.get $a) (i32.add (local.get $i) (i32.const 32)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd52") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i8)) (local $b (ref null $i8)) (local $h i64)
    (local.set $a (call $new_i8 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i8)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i8 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd52 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i8 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i8 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd53 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 2)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (local.get $i) (i32.const 4)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 2)) (i32.and (i32.or (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4)))) (i32.or (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $a) (local.get $i)))))
      (local.set $s (i32.or (local.get $s) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 4)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd53") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd53 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd54 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.le_s (local.get $i) (local.get $e)))
      (array.set $i16 (local.get $a) (i32.add (local.get $i) (i32.const 9)) (i32.xor (i32.const 5) (i32.or (array.get_u $i16 (local.get $b) (i32.add (local.get $i) (i32.const 16))) (array.get_u $i16 (local.get $b) (local.get $i)))))
      (local.set $s (i32.or (local.get $s) (array.get_u $i16 (local.get $a) (local.get $i))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd54") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd54 (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd55 (param $a (ref null $f32)) (param $b (ref null $f32)) (param $i i32) (param $e i32) (result i64) (local $s f32) (local $x f32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $e)))
      (array.set $f32 (local.get $b) (local.get $i) (array.get $f32 (local.get $a) (i32.add (local.get $i) (i32.const 8))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i64.xor (i64.extend_i32_u (i32.reinterpret_f32 (local.get $s))) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd55") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $f32)) (local $b (ref null $f32)) (local $h i64)
    (local.set $a (call $new_f32 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $f32)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_f32 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd55 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_f32 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_f32 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd56 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 8)) (i32.xor (i32.or (i32.const 2) (i32.const 1)) (i32.mul (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 5))) (array.get $i32 (local.get $a) (i32.add (local.get $i) (i32.const 2))))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br_if $l (i32.gt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd56") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd56 (local.get $a) (local.get $i) (i32.sub (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  (func $rnd57 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (array.set $i16 (local.get $b) (i32.add (local.get $i) (i32.const 3)) (i32.mul (i32.and (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 8))) (array.get_u $i16 (local.get $b) (i32.add (local.get $i) (i32.const 16)))) (i32.or (i32.const 6) (array.get_u $i16 (local.get $a) (i32.add (local.get $i) (i32.const 3))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd57") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd57 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd58 (param $a (ref null $i16)) (param $b (ref null $i16)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (if (i32.lt_s (array.get_u $i16 (local.get $b) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))) (i32.const 81)) (then
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 2)) (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
        (array.set $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (i32.sub (array.get_u $i16 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (i32.mul (i32.const 6) (array.get_u $i16 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8))))))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd58") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i16)) (local $b (ref null $i16)) (local $h i64)
    (local.set $a (call $new_i16 (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $i16)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new_i16 (local.get $lb) (i32.const 2)))))
    (local.set $h (call $rnd58 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i16 (local.get $a) (local.get $h)))
    (local.set $h (call $hash_i16 (local.get $b) (local.get $h)))
    (local.get $h))
  (func $rnd59 (param $a (ref null $i32)) (param $i i32) (param $e i32) (result i64) (local $s i32) (local $x i32)
    (block $x (loop $l
      (br_if $x (i32.ge_u (i32.shl (local.get $i) (i32.const 1)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)) (array.len (local.get $a))))
      (br_if $x (i32.ge_u (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 9)) (array.len (local.get $a))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)) (i32.mul (i32.add (array.get $i32 (local.get $a) (i32.shl (local.get $i) (i32.const 1))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 8)))) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)))))
      (array.set $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 9)) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3))))
      (local.set $s (i32.xor (local.get $s) (array.get $i32 (local.get $a) (i32.add (i32.shl (local.get $i) (i32.const 1)) (i32.const 3)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.lt_s (local.get $i) (local.get $e)))))
    (i64.xor (i64.extend_i32_u (local.get $s)) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 31))))
  (func (export "rnd59") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $lc i32) (param $p i32) (result i64)
    (local $a (ref null $i32)) (local $h i64)
    (local.set $a (call $new_i32 (local.get $la) (i32.const 1)))
    (local.set $h (call $rnd59 (local.get $a) (local.get $i) (i32.add (local.get $i) (local.get $n))))
    (local.set $h (call $hash_i32 (local.get $a) (local.get $h)))
    (local.get $h))
  ;; an element read, the loop, the element again
  (func (export "reread") (param $n i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $x i32)
    (local.set $a (call $new_i32 (i32.const 90) (i32.const 1)))
    (local.set $x (array.get $i32 (local.get $a) (i32.const 2)))
    (loop $l
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (i32.sub (local.get $x) (array.get $i32 (local.get $a) (i32.const 2))))
  ;; a loop around, that reads an element no store of its own changes
  (func (export "around") (param $n i32) (param $r i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $s i32)
    (local.set $a (call $new_i32 (i32.const 90) (i32.const 1)))
    (loop $o
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.const 3))))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $a) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (local.get $r)))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (local.get $s))
  ;; the same of a loop whose rounds all are vectors
  (func (export "reread_all") (result i32) (local $a (ref null $i32)) (local $i i32) (local $x i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (array.set $i32 (local.get $a) (i32.const 2) (i32.const 11))
    (loop $l
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 64))))
    (array.get $i32 (local.get $a) (i32.const 2)))
  (func (export "around_all") (param $r i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (loop $o
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.const 3))))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $a) (local.get $i) (local.get $r))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 64))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (local.get $s))
  ;; the same of a loop whose rounds are one round of vectors, which is no loop
  ;; then and has the passes ahead of the vectors run again
  (func (export "reread_once") (param $x i32) (result i32) (local $a (ref null $i32)) (local $i i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (array.set $i32 (local.get $a) (i32.const 2) (local.get $x))
    (loop $l
      (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
      (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 16))))
    (array.get $i32 (local.get $a) (i32.const 2)))
  (func (export "around_once") (param $r i32) (result i32) (local $a (ref null $i32)) (local $i i32) (local $s i32)
    (local.set $a (array.new_default $i32 (i32.const 64)))
    (array.set $i32 (local.get $a) (i32.const 3) (local.get $r))
    (loop $o
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (i32.const 3))))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $a) (local.get $i) (i32.const 77))
        (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 16))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (local.get $s))
  ;; an array the loop runs past, with nothing behind it
  (func $within (param $a (ref null $i32)) (param $b (ref null $i32)) (param $n i32) (local $i i32) (local $m i32)
    (local.set $m (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $a) (local.get $i) (local.get $i))
      (if (i32.lt_u (local.get $i) (local.get $m)) (then (array.set $i32 (local.get $b) (local.get $i) (i32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "within") (param $n i32) (param $m i32) (result i64) (local $a (ref null $i32)) (local $b (ref null $i32))
    (local.set $a (array.new_default $i32 (local.get $n)))
    (local.set $b (array.new_default $i32 (local.get $m)))
    (call $within (local.get $a) (local.get $b) (local.get $n))
    (i64.add (call $hash_i32 (local.get $b) (i64.const 0)) (i64.extend_i32_u (array.get $i32 (local.get $a) (i32.sub (local.get $n) (i32.const 1))))))
  ;; the same, with the array of another type behind it that the loop writes
  ;; whole
  (func $next_to (param $a (ref null $f32)) (param $b (ref null $i32)) (param $n i32) (local $i i32) (local $m i32)
    (local.set $m (array.len (local.get $a)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $i32 (local.get $b) (local.get $i) (local.get $i))
      (if (i32.lt_u (local.get $i) (local.get $m)) (then (array.set $f32 (local.get $a) (local.get $i) (f32.const 3))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "next_to") (param $n i32) (param $m i32) (result i64) (local $a (ref null $f32)) (local $b (ref null $i32))
    (local.set $a (array.new_default $f32 (i32.add (local.get $m) (i32.const 1))))
    (local.set $a (array.new_default $f32 (local.get $m)))
    (local.set $b (array.new_default $i32 (local.get $n)))
    (call $next_to (local.get $a) (local.get $b) (local.get $n))
    (call $hash_i32 (local.get $b) (i64.const 0)))
  ;; an array that is b or none, where b's length says that the index is in it:
  ;; read in the rounds in which b holds more than k, and in all
  (func $or_none (param $b (ref null $i32)) (param $z i32) (param $k i32) (result i32) (local $a (ref null $i32)) (local $n i32) (local $i i32) (local $s i32)
    (if (local.get $z) (then (local.set $a (local.get $b))))
    (local.set $n (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s)
        (if (result i32) (i32.gt_s (array.get $i32 (local.get $b) (local.get $i)) (local.get $k))
          (then (array.get $i32 (local.get $a) (local.get $i))) (else (i32.const 0)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "or_none") (param $n i32) (param $z i32) (param $k i32) (result i32)
    (call $or_none (array.new $i32 (i32.const 3) (local.get $n)) (local.get $z) (local.get $k)))
  (func $or_none_all (param $b (ref null $i32)) (param $z i32) (result i32) (local $a (ref null $i32)) (local $n i32) (local $i i32) (local $s i32)
    (if (local.get $z) (then (local.set $a (local.get $b))))
    (local.set $n (array.len (local.get $b)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (local.set $s (i32.add (local.get $s) (array.get $i32 (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "or_none_all") (param $n i32) (param $z i32) (result i32)
    (call $or_none_all (array.new $i32 (i32.const 3) (local.get $n)) (local.get $z)))
  ;; a new array a round, from the one before it, which the collector moves
  (func (export "moves") (param $n i32) (param $r i32) (result i64) (local $a (ref null $i32)) (local $b (ref null $i32)) (local $i i32)
    (local.set $a (call $new_i32 (local.get $n) (i32.const 1)))
    (loop $o
      (local.set $b (array.new_default $i32 (local.get $n)))
      (local.set $i (i32.const 0))
      (loop $l
        (array.set $i32 (local.get $b) (local.get $i) (i32.add (array.get $i32 (local.get $a) (local.get $i)) (local.get $r)))
        (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
      (local.set $a (local.get $b))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (call $hash_i32 (local.get $a) (i64.const 0)))
  ;; sixteen numbers made ahead of the loop that adds them to an array, on the
  ;; way there and where one round leaves it out: the array is older, and the
  ;; collector moves it
  (global $kept (mut (ref null $i32)) (ref.null $i32))
  (func (export "made") (param $r i32) (param $x i32) (result i64) (local $a (ref $i32)) (local $b (ref $i32)) (local $i i32)
    (local.set $a (array.new $i32 (i32.const 3) (i32.const 64)))
    (global.set $kept (local.get $a))
    (loop $o
      (local.set $b (array.new_fixed $i32 16 (local.get $x) (i32.const 1) (i32.const 2) (i32.const 3) (i32.const 4) (i32.const 5) (i32.const 6) (i32.const 7) (i32.const 8) (i32.const 9) (i32.const 10) (i32.const 11) (i32.const 12) (i32.const 13) (i32.const 14) (i32.const 15)))
      (if (i32.ne (local.get $r) (i32.const 3)) (then
        (local.set $i (i32.const 0))
        (loop $l
          (array.set $i32 (local.get $a) (local.get $i)
            (i32.add (array.get $i32 (local.get $a) (local.get $i)) (array.get $i32 (local.get $b) (local.get $i))))
          (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 16))))))
      (br_if $o (local.tee $r (i32.sub (local.get $r) (i32.const 1)))))
    (call $hash_i32 (global.get $kept) (i64.const 0)))
  ;; one object under two array types, one the other's subtype
  (func $types (param $a (ref null $i32)) (param $b (ref null $sub)) (param $n i32) (local $i i32)
    (loop $l
      (array.set $i32 (local.get $a) (i32.add (local.get $i) (i32.const 1)) (i32.add (array.get $sub (local.get $b) (local.get $i)) (i32.const 1)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n)))))
  (func (export "types") (param $n i32) (param $same i32) (result i64) (local $a (ref null $i32)) (local $b (ref null $sub))
    (local.set $b (array.new $sub (i32.const 5) (i32.const 90)))
    (local.set $a (if (result (ref null $i32)) (local.get $same) (then (local.get $b)) (else (call $new_i32 (i32.const 90) (i32.const 1)))))
    (call $types (local.get $a) (local.get $b) (local.get $n))
    (call $hash_i32 (local.get $a) (i64.const 0)))
  ;; an array a struct holds, read from it in every round, behind a store of numbers
  (func $held (param $s (ref null $box)) (param $n i32) (local $i i32)
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
      (array.set $i32 (struct.get $box 0 (local.get $s)) (local.get $i)
        (i32.add (array.get $i32 (struct.get $box 0 (local.get $s)) (local.get $i)) (struct.get $box 1 (local.get $s))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l))))
  (func (export "held") (param $n i32) (result i64) (local $s (ref null $box))
    (local.set $s (struct.new $box (call $new_i32 (i32.const 90) (i32.const 1)) (i32.const 11)))
    (call $held (local.get $s) (local.get $n))
    (call $hash_i32 (struct.get $box 0 (local.get $s)) (i64.const 0)))
  ;; rows of an array of arrays: c = a * b
  (func $rows (param $n i32) (param $seed i32) (result (ref $grid)) (local $g (ref $grid)) (local $i i32)
    (local.set $g (array.new_default $grid (local.get $n)))
    (loop $l
      (array.set $grid (local.get $g) (local.get $i) (call $new_f64 (local.get $n) (i32.add (local.get $seed) (local.get $i))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $g))
  (func (export "rows") (param $n i32) (result i64) (local $a (ref null $grid)) (local $b (ref null $grid)) (local $c (ref null $grid))
    (local $i i32) (local $j i32) (local $k i32) (local $x f64) (local $r (ref null $f64)) (local $q (ref null $f64)) (local $h i64)
    (local.set $a (call $rows (local.get $n) (i32.const 1)))
    (local.set $b (call $rows (local.get $n) (i32.const 100)))
    (local.set $c (call $rows (local.get $n) (i32.const 200)))
    (loop $li
      (local.set $k (i32.const 0))
      (local.set $r (array.get $grid (local.get $c) (local.get $i)))
      (loop $lk
        (local.set $x (array.get $f64 (array.get $grid (local.get $a) (local.get $i)) (local.get $k)))
        (local.set $q (array.get $grid (local.get $b) (local.get $k)))
        (local.set $j (i32.const 0))
        (loop $lj
          (array.set $f64 (local.get $r) (local.get $j)
            (f64.add (array.get $f64 (local.get $r) (local.get $j)) (f64.mul (local.get $x) (array.get $f64 (local.get $q) (local.get $j)))))
          (br_if $lj (i32.ne (local.tee $j (i32.add (local.get $j) (i32.const 1))) (local.get $n))))
        (br_if $lk (i32.ne (local.tee $k (i32.add (local.get $k) (i32.const 1))) (local.get $n))))
      (local.set $h (call $hash_f64 (local.get $r) (local.get $h)))
      (br_if $li (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
)
