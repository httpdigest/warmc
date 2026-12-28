;; Loops that only move references, made one array.copy or array.fill (opt.c
;; vectorize_one, rt.c ref_move and arr_fill).  Most functions run n rounds from
;; i over an array of la boxes and one of lb, where -1 is no array and -2 the
;; first one again, and hash which box is where in the end.  From
;; test/gen_ref_moves.py; wateval.py, an interpreter, works out the answers.
;;
;;   copy*       all of one array into another, up and down, and past an end
;;   ahead* behind*
;;               within one array, from d places ahead or behind, up and down:
;;               where a round reads what an earlier one wrote it is no copy
;;   apart*      from p places away, of one array or two, known when it runs
;;   clear* fill a value from outside the loop, null or a box
;;   renamed*    cast to the type it has by another name: values of two types
;;               are in one array
;;   unnamed*    an array's type by a name that nothing makes one by, which
;;               the runtime has no description of: no move
;;   past        what the counter is behind the loop
;;   tests*      that leave the loop, for a throw
;;   cast        to the type it has; nonnull traps at a null, and is no move
;;   sums xors* latest on_condition one_of_two two swap every2nd reversed
;;               loops that do more, or no copy in order
;;   clear_2nd clear_4th
;;               every second or fourth only, of which the others stay
;;   queue grow  thousands of moves while the collector marks and moves
;;   some i31s   references that are never null, and that are no objects
;;   moved filled_*
;;               array.copy, array.new and array.fill themselves, by the
;;               runtime: every length, from every place
;;
;; stats -O2: ref_moves=58
;; flags: -O2 -fexact-trap
;; flags: WARMC_GC_FIRST_KB=64 WARMC_GC_MIN_KB=64 -O2
;; flags: WARMC_GC_STRESS=1 WARMC_GC_VERIFY=1 -O2
;;
;; run: copy 0 0 90 90 0 => i64:-6879329233968124735
;; run: copy 0 1 90 90 0 => i64:8885250524481627407
;; run: copy 0 22 90 90 0 => i64:8762165109509299412
;; run: copy 0 23 90 90 0 => i64:-1558119036560513554
;; run: copy 0 24 90 90 0 => i64:6551040225172510853
;; run: copy 0 25 90 90 0 => i64:5020599272021840243
;; run: copy 0 26 90 90 0 => i64:4262778498548704324
;; run: copy 0 31 90 90 0 => i64:3556473160962657863
;; run: copy 0 32 90 90 0 => i64:5944595655154169038
;; run: copy 0 33 90 90 0 => i64:2781069005429836339
;; run: copy 0 70 90 90 0 => i64:8660416857310361850
;; run: copy 0 90 90 90 0 => i64:-4383837595238664638
;; run: copy 0 60 90 -2 0 => i64:-4383837595238664638
;; run: copy 0 91 90 200 0 => trap: out of bounds array access
;; run: copy 0 91 200 90 0 => trap: out of bounds array access
;; run: copy 7 60 70 70 0 => i64:-2514483409776577220
;; run: copy 0 40 -1 90 0 => trap: null reference
;; run: copy 0 40 90 -1 0 => trap: null reference
;; run: copy 0 0 -1 -1 0 => i64:0
;; run: copy -1 40 90 90 0 => trap: out of bounds array access
;; run: copy_dn 0 1 90 90 0 => i64:8885250524481627407
;; run: copy_dn 21 22 90 90 0 => i64:8762165109509299412
;; run: copy_dn 22 23 90 90 0 => i64:-1558119036560513554
;; run: copy_dn 23 24 90 90 0 => i64:6551040225172510853
;; run: copy_dn 24 25 90 90 0 => i64:5020599272021840243
;; run: copy_dn 25 26 90 90 0 => i64:4262778498548704324
;; run: copy_dn 30 31 90 90 0 => i64:3556473160962657863
;; run: copy_dn 31 32 90 90 0 => i64:5944595655154169038
;; run: copy_dn 32 33 90 90 0 => i64:2781069005429836339
;; run: copy_dn 69 70 90 90 0 => i64:8660416857310361850
;; run: copy_dn 89 90 90 90 0 => i64:-4383837595238664638
;; run: copy_dn 89 90 90 -2 0 => i64:-4383837595238664638
;; run: copy_dn 90 40 90 200 0 => trap: out of bounds array access
;; run: copy_dn 30 32 90 90 0 => trap: out of bounds array access
;; run: copy_ne 0 1 90 90 0 => i64:8885250524481627407
;; run: copy_ne 0 22 90 90 0 => i64:8762165109509299412
;; run: copy_ne 0 23 90 90 0 => i64:-1558119036560513554
;; run: copy_ne 0 24 90 90 0 => i64:6551040225172510853
;; run: copy_ne 0 25 90 90 0 => i64:5020599272021840243
;; run: copy_ne 0 26 90 90 0 => i64:4262778498548704324
;; run: copy_ne 0 31 90 90 0 => i64:3556473160962657863
;; run: copy_ne 0 32 90 90 0 => i64:5944595655154169038
;; run: copy_ne 0 33 90 90 0 => i64:2781069005429836339
;; run: copy_ne 0 70 90 90 0 => i64:8660416857310361850
;; run: copy_ne 0 90 90 90 0 => i64:-4383837595238664638
;; run: ahead1 0 23 90 0 0 => i64:2056279442682259838
;; run: ahead1 0 24 90 0 0 => i64:5276952358526543707
;; run: ahead1 0 40 90 0 0 => i64:5319548626151622759
;; run: ahead1 0 89 90 0 0 => i64:791886010570324542
;; run: ahead1 0 90 90 0 0 => trap: out of bounds array access
;; run: behind1 0 23 90 0 0 => i64:7014246787304832698
;; run: behind1 0 24 90 0 0 => i64:-4988465391648843413
;; run: behind1 0 40 90 0 0 => i64:980703568381478058
;; run: behind1 0 89 90 0 0 => i64:-8227409640152252782
;; run: behind1 0 90 90 0 0 => trap: out of bounds array access
;; run: ahead1_dn 22 23 90 0 0 => i64:1352466193867764158
;; run: ahead1_dn 23 24 90 0 0 => i64:-4582323908052757193
;; run: ahead1_dn 39 40 90 0 0 => i64:-2904566740356496783
;; run: ahead1_dn 88 89 90 0 0 => i64:1945960583817663710
;; run: ahead1_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: behind1_dn 22 23 90 0 0 => i64:-2272637296613535152
;; run: behind1_dn 23 24 90 0 0 => i64:6623185498701391900
;; run: behind1_dn 39 40 90 0 0 => i64:2636613545471295509
;; run: behind1_dn 88 89 90 0 0 => i64:6302586240674589791
;; run: behind1_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: ahead2 0 23 90 0 0 => i64:875653648407862685
;; run: ahead2 0 24 90 0 0 => i64:4338526876630446289
;; run: ahead2 0 40 90 0 0 => i64:5232480693498437877
;; run: ahead2 0 88 90 0 0 => i64:-4340312962618205529
;; run: ahead2 0 90 90 0 0 => trap: out of bounds array access
;; run: behind2 0 23 90 0 0 => i64:3888998368123484889
;; run: behind2 0 24 90 0 0 => i64:-3384851007033967551
;; run: behind2 0 40 90 0 0 => i64:7299473046067432774
;; run: behind2 0 88 90 0 0 => i64:5886662209854649934
;; run: behind2 0 90 90 0 0 => trap: out of bounds array access
;; run: ahead2_dn 22 23 90 0 0 => i64:-8587980158573017114
;; run: ahead2_dn 23 24 90 0 0 => i64:1519134731435148143
;; run: ahead2_dn 39 40 90 0 0 => i64:-3097501419860718717
;; run: ahead2_dn 87 88 90 0 0 => i64:7384540718320769098
;; run: ahead2_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: behind2_dn 22 23 90 0 0 => i64:4498499652149870136
;; run: behind2_dn 23 24 90 0 0 => i64:3745810669181392958
;; run: behind2_dn 39 40 90 0 0 => i64:-1342970778517297063
;; run: behind2_dn 87 88 90 0 0 => i64:-4027030502171057396
;; run: behind2_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: ahead30 0 23 90 0 0 => i64:6598908872462054149
;; run: ahead30 0 24 90 0 0 => i64:1425023451801188225
;; run: ahead30 0 40 90 0 0 => i64:-7243774548277014074
;; run: ahead30 0 60 90 0 0 => i64:5914496452351546513
;; run: ahead30 0 90 90 0 0 => trap: out of bounds array access
;; run: behind30 0 23 90 0 0 => i64:2656497251541585221
;; run: behind30 0 24 90 0 0 => i64:7556711953442462871
;; run: behind30 0 40 90 0 0 => i64:-4656322237913555123
;; run: behind30 0 60 90 0 0 => i64:-1471539194217834354
;; run: behind30 0 90 90 0 0 => trap: out of bounds array access
;; run: ahead30_dn 22 23 90 0 0 => i64:6598908872462054149
;; run: ahead30_dn 23 24 90 0 0 => i64:1425023451801188225
;; run: ahead30_dn 39 40 90 0 0 => i64:2908903899429976925
;; run: ahead30_dn 59 60 90 0 0 => i64:-2737613237284086904
;; run: ahead30_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: behind30_dn 22 23 90 0 0 => i64:2656497251541585221
;; run: behind30_dn 23 24 90 0 0 => i64:7556711953442462871
;; run: behind30_dn 39 40 90 0 0 => i64:6911625129040316461
;; run: behind30_dn 59 60 90 0 0 => i64:1104475791017654965
;; run: behind30_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: ahead50 0 23 90 0 0 => i64:4437073089399692186
;; run: ahead50 0 24 90 0 0 => i64:-3192449151859522048
;; run: ahead50 0 40 90 0 0 => i64:123981044597186262
;; run: ahead50 0 40 90 0 0 => i64:123981044597186262
;; run: ahead50 0 90 90 0 0 => trap: out of bounds array access
;; run: behind50 0 23 90 0 0 => i64:6048806763694712086
;; run: behind50 0 24 90 0 0 => i64:-4088820033627817175
;; run: behind50 0 40 90 0 0 => i64:7824603355269124606
;; run: behind50 0 40 90 0 0 => i64:7824603355269124606
;; run: behind50 0 90 90 0 0 => trap: out of bounds array access
;; run: ahead50_dn 22 23 90 0 0 => i64:4437073089399692186
;; run: ahead50_dn 23 24 90 0 0 => i64:-3192449151859522048
;; run: ahead50_dn 39 40 90 0 0 => i64:123981044597186262
;; run: ahead50_dn 39 40 90 0 0 => i64:123981044597186262
;; run: ahead50_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: behind50_dn 22 23 90 0 0 => i64:6048806763694712086
;; run: behind50_dn 23 24 90 0 0 => i64:-4088820033627817175
;; run: behind50_dn 39 40 90 0 0 => i64:7824603355269124606
;; run: behind50_dn 39 40 90 0 0 => i64:7824603355269124606
;; run: behind50_dn 89 90 90 0 0 => trap: out of bounds array access
;; run: apart 20 50 100 -2 -20 => i64:7859729352370747027
;; run: apart 20 50 100 -2 -3 => i64:-3333745182867534775
;; run: apart 20 50 100 -2 -1 => i64:-9138462471777470007
;; run: apart 20 50 100 -2 0 => i64:-8735437863140733506
;; run: apart 20 50 100 -2 1 => i64:-3967627159483700989
;; run: apart 20 50 100 -2 2 => i64:4572306390834893739
;; run: apart 20 50 100 -2 29 => i64:7155897282733399753
;; run: apart 20 50 100 100 -20 => i64:-8242900302370324140
;; run: apart 20 50 100 100 -3 => i64:7318606831037501562
;; run: apart 20 50 100 100 -1 => i64:-6132890874195242478
;; run: apart 20 50 100 100 0 => i64:1588905583141582192
;; run: apart 20 50 100 100 1 => i64:8577627754263931591
;; run: apart 20 50 100 100 2 => i64:4227175184291053221
;; run: apart 20 50 100 100 29 => i64:-1637563589335038626
;; run: apart_dn 70 50 100 -2 -20 => i64:5360127426537460212
;; run: apart_dn 70 50 100 -2 -3 => i64:693000222111608375
;; run: apart_dn 70 50 100 -2 -1 => i64:3708983746793903965
;; run: apart_dn 70 50 100 -2 0 => i64:-8735437863140733506
;; run: apart_dn 70 50 100 -2 1 => i64:7305297666893739162
;; run: apart_dn 70 50 100 -2 2 => i64:5713506918217055193
;; run: apart_dn 70 50 100 -2 29 => i64:6483569858475103707
;; run: apart_dn 70 50 100 100 -20 => i64:-5459624161788651179
;; run: apart_dn 70 50 100 100 -3 => i64:4593365723149393775
;; run: apart_dn 70 50 100 100 -1 => i64:-4046528262045491330
;; run: apart_dn 70 50 100 100 0 => i64:-5405598429901723722
;; run: apart_dn 70 50 100 100 1 => i64:3306126491717030382
;; run: apart_dn 70 50 100 100 2 => i64:4296886352927875940
;; run: apart_dn 70 50 100 100 29 => i64:-1194111912275526165
;; run: seen 20 50 100 -2 -20 => i64:7859729352370747027
;; run: seen 20 50 100 -2 -3 => i64:-3333745182867534775
;; run: seen 20 50 100 -2 -1 => i64:-9138462471777470007
;; run: seen 20 50 100 -2 0 => i64:-8735437863140733506
;; run: seen 20 50 100 -2 1 => i64:-3967627159483700989
;; run: seen 20 50 100 -2 2 => i64:4572306390834893739
;; run: seen 20 50 100 -2 29 => i64:7155897282733399753
;; run: seen 20 50 100 100 -20 => i64:-8242900302370324140
;; run: seen 20 50 100 100 -3 => i64:7318606831037501562
;; run: seen 20 50 100 100 -1 => i64:-6132890874195242478
;; run: seen 20 50 100 100 0 => i64:1588905583141582192
;; run: seen 20 50 100 100 1 => i64:8577627754263931591
;; run: seen 20 50 100 100 2 => i64:4227175184291053221
;; run: seen 20 50 100 100 29 => i64:-1637563589335038626
;; run: seen_to 20 50 100 -2 -20 => i64:-1101827671428774199
;; run: seen_to 20 50 100 -2 -3 => i64:-8007248013087314035
;; run: seen_to 20 50 100 -2 -1 => i64:1166967373599354817
;; run: seen_to 20 50 100 -2 0 => i64:-8735437863140733506
;; run: seen_to 20 50 100 -2 1 => i64:8047238886377868392
;; run: seen_to 20 50 100 -2 2 => i64:6663426229733018588
;; run: seen_to 20 50 100 -2 29 => i64:-5053565233413065463
;; run: seen_to 20 50 100 100 -20 => i64:-1280649166042824243
;; run: seen_to 20 50 100 100 -3 => i64:3164513189078660682
;; run: seen_to 20 50 100 100 -1 => i64:-8895799940294594759
;; run: seen_to 20 50 100 100 0 => i64:1588905583141582192
;; run: seen_to 20 50 100 100 1 => i64:-4046528262045491330
;; run: seen_to 20 50 100 100 2 => i64:-3727953672877819388
;; run: seen_to 20 50 100 100 29 => i64:2973360237909617848
;; run: seen_dn 70 50 100 -2 -20 => i64:5360127426537460212
;; run: seen_dn 70 50 100 -2 -3 => i64:693000222111608375
;; run: seen_dn 70 50 100 -2 -1 => i64:3708983746793903965
;; run: seen_dn 70 50 100 -2 0 => i64:-8735437863140733506
;; run: seen_dn 70 50 100 -2 1 => i64:7305297666893739162
;; run: seen_dn 70 50 100 -2 2 => i64:5713506918217055193
;; run: seen_dn 70 50 100 -2 29 => i64:6483569858475103707
;; run: seen_dn 70 50 100 100 -20 => i64:-5459624161788651179
;; run: seen_dn 70 50 100 100 -3 => i64:4593365723149393775
;; run: seen_dn 70 50 100 100 -1 => i64:-4046528262045491330
;; run: seen_dn 70 50 100 100 0 => i64:-5405598429901723722
;; run: seen_dn 70 50 100 100 1 => i64:3306126491717030382
;; run: seen_dn 70 50 100 100 2 => i64:4296886352927875940
;; run: seen_dn 70 50 100 100 29 => i64:-1194111912275526165
;; run: seen_to_dn 70 50 100 -2 -20 => i64:2723013437979371997
;; run: seen_to_dn 70 50 100 -2 -3 => i64:-8716404664347792474
;; run: seen_to_dn 70 50 100 -2 -1 => i64:-8730076390152866430
;; run: seen_to_dn 70 50 100 -2 0 => i64:-8735437863140733506
;; run: seen_to_dn 70 50 100 -2 1 => i64:-3548061026831989847
;; run: seen_to_dn 70 50 100 -2 2 => i64:-7368332273127577579
;; run: seen_to_dn 70 50 100 -2 29 => i64:-9097063250429900621
;; run: seen_to_dn 70 50 100 100 -20 => i64:2785949658809216958
;; run: seen_to_dn 70 50 100 100 -3 => i64:9059102414454333879
;; run: seen_to_dn 70 50 100 100 -1 => i64:8577627754263931591
;; run: seen_to_dn 70 50 100 100 0 => i64:-5405598429901723722
;; run: seen_to_dn 70 50 100 100 1 => i64:6563494967383875451
;; run: seen_to_dn 70 50 100 100 2 => i64:3207097148926260035
;; run: seen_to_dn 70 50 100 100 29 => i64:2759231131582772216
;; run: clear 0 0 90 0 0 => i64:-4641514402949245960
;; run: clear 0 1 90 0 0 => i64:958638696390122353
;; run: clear 0 22 90 0 0 => i64:-570383467527243418
;; run: clear 0 23 90 0 0 => i64:-7055237787732108435
;; run: clear 0 24 90 0 0 => i64:-6278340627270844653
;; run: clear 0 25 90 0 0 => i64:-5710211602924567347
;; run: clear 0 26 90 0 0 => i64:5056663951131455640
;; run: clear 0 31 90 0 0 => i64:-399008079472555208
;; run: clear 0 32 90 0 0 => i64:6495607352985591308
;; run: clear 0 33 90 0 0 => i64:-6925685481706807704
;; run: clear 0 70 90 0 0 => i64:8687619675186003604
;; run: clear 0 90 90 0 0 => i64:6192705170411674303
;; run: clear 5 86 90 0 0 => trap: out of bounds array access
;; run: clear 0 30 -1 0 0 => trap: null reference
;; run: clear -2 30 90 0 0 => trap: out of bounds array access
;; run: clear_dn 0 1 90 0 0 => i64:958638696390122353
;; run: clear_dn 21 22 90 0 0 => i64:-570383467527243418
;; run: clear_dn 22 23 90 0 0 => i64:-7055237787732108435
;; run: clear_dn 23 24 90 0 0 => i64:-6278340627270844653
;; run: clear_dn 24 25 90 0 0 => i64:-5710211602924567347
;; run: clear_dn 25 26 90 0 0 => i64:5056663951131455640
;; run: clear_dn 30 31 90 0 0 => i64:-399008079472555208
;; run: clear_dn 31 32 90 0 0 => i64:6495607352985591308
;; run: clear_dn 32 33 90 0 0 => i64:-6925685481706807704
;; run: clear_dn 69 70 90 0 0 => i64:8687619675186003604
;; run: clear_dn 89 90 90 0 0 => i64:6192705170411674303
;; run: clear_dn 60 62 90 0 0 => trap: out of bounds array access
;; run: fill 0 0 90 0 0 => i64:-4641514402949245960
;; run: fill 0 1 90 0 0 => i64:-7060272343879567711
;; run: fill 0 22 90 0 0 => i64:-217983933144881645
;; run: fill 0 23 90 0 0 => i64:-6205499078349972151
;; run: fill 0 24 90 0 0 => i64:-3102598823187025596
;; run: fill 0 25 90 0 0 => i64:-2479185376685560875
;; run: fill 0 26 90 0 0 => i64:-54187387777410160
;; run: fill 0 31 90 0 0 => i64:3455847005284197174
;; run: fill 0 32 90 0 0 => i64:3463744422438914982
;; run: fill 0 33 90 0 0 => i64:3719663107965519172
;; run: fill 0 70 90 0 0 => i64:-2391445849532655629
;; run: fill 0 88 90 0 0 => trap: out of bounds array access
;; run: renamed 0 23 90 90 0 => i64:8081750918498999988
;; run: renamed 0 23 90 -2 0 => i64:8830486315711912071
;; run: renamed 0 24 90 90 0 => i64:4087556300580161172
;; run: renamed 0 24 90 -2 0 => i64:4039949729766090367
;; run: renamed 0 60 90 90 0 => i64:-5890976189298177018
;; run: renamed 0 60 90 -2 0 => i64:-2034296510555988949
;; run: renamed 0 89 90 90 0 => i64:1312666534987100359
;; run: renamed 0 89 90 -2 0 => i64:8877683392983171794
;; run: renamed 0 90 90 90 0 => trap: out of bounds array access
;; run: renamed_dn 22 23 90 90 0 => i64:5242784389751691254
;; run: renamed_dn 22 23 90 -2 0 => i64:1433974090847362847
;; run: renamed_dn 23 24 90 90 0 => i64:-5498970358342359876
;; run: renamed_dn 23 24 90 -2 0 => i64:-5918909870615677511
;; run: renamed_dn 59 60 90 90 0 => i64:4005159627011208265
;; run: renamed_dn 59 60 90 -2 0 => i64:9086444182368188100
;; run: renamed_dn 88 89 90 90 0 => i64:8629939843920864416
;; run: renamed_dn 88 89 90 -2 0 => i64:-5216297777588634750
;; run: renamed_ahead 0 23 90 0 0 => i64:2056279442682259838
;; run: renamed_ahead 0 24 90 0 0 => i64:5276952358526543707
;; run: renamed_ahead 0 60 90 0 0 => i64:6473990338877612655
;; run: renamed_ahead 0 89 90 0 0 => i64:791886010570324542
;; run: renamed_behind 0 23 90 0 0 => i64:7014246787304832698
;; run: renamed_behind 0 24 90 0 0 => i64:-4988465391648843413
;; run: renamed_behind 0 60 90 0 0 => i64:8067332866683947322
;; run: renamed_behind 0 89 90 0 0 => i64:-8227409640152252782
;; run: unnamed 0 23 90 90 0 => i64:-1558119036560513554
;; run: unnamed 0 23 90 -2 0 => i64:-4383837595238664638
;; run: unnamed 0 24 90 90 0 => i64:6551040225172510853
;; run: unnamed 0 24 90 -2 0 => i64:-4383837595238664638
;; run: unnamed 0 60 90 90 0 => i64:-5275034285611633288
;; run: unnamed 0 60 90 -2 0 => i64:-4383837595238664638
;; run: unnamed_clear 0 23 90 0 0 => i64:-7055237787732108435
;; run: unnamed_clear 0 24 90 0 0 => i64:-6278340627270844653
;; run: unnamed_clear 0 60 90 0 0 => i64:-1038933726444212152
;; run: past 0 0 90 90 0 => i64:-6879329233968124735
;; run: past 0 23 90 90 0 => i64:-537323459895581228
;; run: past 0 24 90 90 0 => i64:8683654785001132275
;; run: past 0 40 90 90 0 => i64:-2267374353869605813
;; run: tests 0 90 90 90 0 => i64:-4383837595238664638
;; run: tests 0 90 90 60 0 => i64:1259095145826016706
;; run: tests 0 90 60 90 0 => i64:2895527089603585225
;; run: tests 0 90 24 25 0 => i64:3287386547363946923
;; run: tests 0 90 23 90 0 => i64:-9060007663420169123
;; run: tests 0 90 90 0 0 => i64:-4641514402949245960
;; run: tests 0 90 90 -1 0 => trap: null reference
;; run: tests 0 90 -1 90 0 => trap: null reference
;; run: tests 0 90 0 -1 0 => i64:0
;; run: tests 0 90 90 -2 0 => i64:-4383837595238664638
;; run: tests_p 0 89 90 0 0 => i64:-4641514402949245960
;; run: tests_p 0 89 90 0 1 => i64:7073007275855849990
;; run: tests_p 0 89 90 0 23 => i64:5512158081737850093
;; run: tests_p 0 89 90 0 24 => i64:7734173403155653988
;; run: tests_p 0 89 90 0 25 => i64:3784355656646950879
;; run: tests_p 0 89 90 0 60 => i64:-7935886028628288320
;; run: tests_p 0 89 90 0 89 => i64:791886010570324542
;; run: tests_p 0 89 90 0 90 => i64:791886010570324542
;; run: tests_p 0 90 90 0 99 => trap: out of bounds array access
;; run: cast 0 23 90 0 0 => i64:2056279442682259838
;; run: cast 0 24 90 0 0 => i64:5276952358526543707
;; run: cast 0 40 90 0 0 => i64:5319548626151622759
;; run: cast 0 89 90 0 0 => i64:791886010570324542
;; run: cast 0 90 90 0 0 => trap: out of bounds array access
;; run: nonnull 0 60 90 90 0 => trap: null reference
;; run: nonnull 0 5 90 90 0 => i64:2053171751616416239
;; run: sums 0 60 90 90 0 => i64:-2767339308321899649
;; run: sums 0 60 90 -2 0 => i64:-2886160698020594217
;; run: xors 0 1 90 90 0 => i64:8885250524481627407
;; run: xors 0 1 90 -2 0 => i64:-4383837595238664638
;; run: xors 0 23 90 90 0 => i64:7278029795710353847
;; run: xors 0 23 90 -2 0 => i64:5375068337995046184
;; run: xors 0 24 90 90 0 => i64:3413897061183186491
;; run: xors 0 24 90 -2 0 => i64:-533120268460995377
;; run: xors 0 25 90 90 0 => i64:-5592091456889821237
;; run: xors 0 25 90 -2 0 => i64:2677374868891067186
;; run: xors 0 60 90 90 0 => i64:-5796403767896238704
;; run: xors 0 60 90 -2 0 => i64:-4872347464385418600
;; run: xors64 0 1 90 90 0 => i64:8885250524481627407
;; run: xors64 0 1 90 -2 0 => i64:-4383837595238664638
;; run: xors64 0 23 90 90 0 => i64:7895009700505983031
;; run: xors64 0 23 90 -2 0 => i64:8682853025986881716
;; run: xors64 0 24 90 90 0 => i64:-4844785796854197676
;; run: xors64 0 24 90 -2 0 => i64:-2451733730580000818
;; run: xors64 0 25 90 90 0 => i64:-2779458409020432465
;; run: xors64 0 25 90 -2 0 => i64:-2582945730812311784
;; run: xors64 0 60 90 90 0 => i64:955906375563894090
;; run: xors64 0 60 90 -2 0 => i64:-6908330676326588623
;; run: latest 0 1 90 90 77 => i64:8885250524481627407
;; run: latest 0 1 90 -2 77 => i64:-4383837595238664638
;; run: latest 0 23 90 90 77 => i64:-8075375084489739762
;; run: latest 0 23 90 -2 77 => i64:7573293173160501124
;; run: latest 0 24 90 90 77 => i64:-8940470451172598828
;; run: latest 0 24 90 -2 77 => i64:7815637423175316243
;; run: latest 0 25 90 90 77 => i64:7634874534363992906
;; run: latest 0 25 90 -2 77 => i64:-5973714747475533951
;; run: latest 0 60 90 90 77 => i64:-5632098471553008003
;; run: latest 0 60 90 -2 77 => i64:8445454747857706818
;; run: on_condition 0 60 90 90 0 => i64:8621179280576107959
;; run: one_of_two 0 60 90 0 0 => i64:-1038933726444212152
;; run: one_of_two 0 60 90 0 1 => i64:-8778456532416078905
;; run: one_of_two 0 60 90 0 30 => i64:-7002912656646867616
;; run: one_of_two 0 60 90 0 60 => i64:6363993428894454564
;; run: two 0 60 90 90 0 => i64:-4188925688404730451
;; run: two 0 60 90 -2 0 => i64:-5523987674502932120
;; run: swap 0 60 90 90 0 => i64:-1954064617104368005
;; run: every2nd 0 40 90 90 0 => i64:-1047131098912216060
;; run: every2nd 0 40 90 -2 0 => i64:3973684410374012337
;; run: reversed 0 90 90 90 0 => i64:-4555488246801413324
;; run: reversed 0 90 90 -2 0 => i64:-971740458796713332
;; run: queue 40 300 => i64:-7779614506071706061
;; run: queue 20 50 => i64:8132415173660386947
;; run: queue 500 9000 => i64:-7674495164395627866
;; run: grow 60 5000 => i64:-8364364773658735458
;; run: grow 3000 900 => i64:-109024009419107017
;; run: some 1 => i64:0
;; run: some 24 => i64:-1515139392659416007
;; run: some 70 => i64:4954686448167018143
;; run: i31s 2 => i64:1216573199260956121
;; run: i31s 25 => i64:-513722399100992093
;; run: i31s 70 => i64:-5838511714263154416
;; run: clear_2nd 0 => i64:0
;; run: clear_2nd 1 => i64:5497558147199
;; run: clear_2nd 24 => i64:5199089053108786733
;; run: clear_2nd 90 => i64:8360243251520638348
;; run: clear_2nd 91 => i64:-2018730723943758046
;; run: clear_4th 0 => i64:0
;; run: clear_4th 1 => i64:5497558147199
;; run: clear_4th 24 => i64:-1687566748648624640
;; run: clear_4th 90 => i64:-1384631586868799565
;; run: clear_4th 91 => i64:4579005137413483782
;; run: moved => i64:3843714335259529319
;; run: filled_i8 => i64:7263883891787848249
;; run: filled_i16 => i64:6081116787953115689
;; run: filled_i32 => i64:-1617140350708900707
;; run: filled_i64 => i64:-585514717052256552
;; run: filled_f32 => i64:8677264498521133200
;; run: filled_f64 => i64:-6977735446920841447
;; run: filled_v128 => i64:-5653235313602554551
(module
  (type $box (array (mut i32)))
  (type $refs (array (mut (ref null $box))))
  (type $some (array (mut (ref $box))))
  (type $i31s (array (mut i31ref)))
  ;; $box and $refs by second names, which nothing here is made by
  (type $box2 (array (mut i32)))
  (type $refs2 (array (mut (ref null $box2))))
  (tag $out (param i32))
  (func $mix (param $h i64) (param $v i64) (result i64)
    (local.set $h (i64.mul (i64.xor (local.get $h) (local.get $v)) (i64.const 1099511628211)))
    (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 29))))
  ;; n boxes, or none at each seventh place; -1 is no array
  (func $new (param $n i32) (param $k i32) (result (ref null $refs)) (local $a (ref null $refs)) (local $i i32)
    (if (i32.eq (local.get $n) (i32.const -1)) (then (return (ref.null $refs))))
    (local.set $a (array.new_default $refs (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (local.get $n)))
      (if (i32.rem_u (i32.add (local.get $i) (local.get $k)) (i32.const 7))
        (then (array.set $refs (local.get $a) (local.get $i) (array.new $box (i32.add (i32.mul (local.get $i) (i32.const 1000)) (local.get $k)) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $a))
  (func $of (param $b (ref null $box)) (result i64)
    (if (result i64) (ref.is_null (local.get $b)) (then (i64.const 5)) (else (i64.extend_i32_u (array.get $box (local.get $b) (i32.const 0))))))
  (func $held (param $a (ref null $refs)) (param $h i64) (result i64) (local $i i32)
    (if (ref.is_null (local.get $a)) (then (return (local.get $h))))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (local.set $h (call $mix (local.get $h) (call $of (array.get $refs (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $h))
  (func $copy (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "copy") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $copy (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $copy_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "copy_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $copy_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $copy_ne (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (loop $l
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $l (i32.ne (local.get $i) (local.get $e))))
    (i32.const 0))
  (func (export "copy_ne") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $copy_ne (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead1 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind1 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind1") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind1 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead1_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead1_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind1_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 1)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind1_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind1_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead2 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 2))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind2 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind2") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind2 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead2_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 2))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead2_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind2_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 2)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind2_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind2_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead30 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 30))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead30") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead30 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind30 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 30)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind30") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind30 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead30_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 30))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead30_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead30_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind30_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 30)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind30_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind30_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead50 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 50))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead50") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead50 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind50 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 50)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind50") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind50 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $ahead50_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 50))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "ahead50_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $ahead50_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $behind50_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 50)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "behind50_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $behind50_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $apart (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "apart") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $apart (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $apart_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "apart_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $apart_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $seen (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (if (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))) (then (throw $out (local.get $i))))
      (if (i32.ge_u (local.get $i) (array.len (local.get $b))) (then (throw $out (local.get $i))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "seen") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $seen (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $seen_to (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (if (i32.ge_u (local.get $i) (array.len (local.get $a))) (then (throw $out (local.get $i))))
      (if (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $b))) (then (throw $out (local.get $i))))
      (array.set $refs (local.get $b) (i32.add (local.get $i) (local.get $p)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "seen_to") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $seen_to (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $seen_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (if (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $a))) (then (throw $out (local.get $i))))
      (if (i32.ge_u (local.get $i) (array.len (local.get $b))) (then (throw $out (local.get $i))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (local.get $p))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "seen_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $seen_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $seen_to_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (if (i32.ge_u (local.get $i) (array.len (local.get $a))) (then (throw $out (local.get $i))))
      (if (i32.ge_u (i32.add (local.get $i) (local.get $p)) (array.len (local.get $b))) (then (throw $out (local.get $i))))
      (array.set $refs (local.get $b) (i32.add (local.get $i) (local.get $p)) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "seen_to_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $seen_to_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $clear (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "clear") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $clear (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $clear_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "clear_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $clear_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $fill (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) (local $v (ref null $box))
    (local.set $v (array.new $box (i32.const 4711) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 3)) (local.get $v))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "fill") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $fill (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $renamed (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (i32.add (local.get $i) (i32.const 1)) (ref.cast (ref null $box2) (array.get $refs (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "renamed") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $renamed (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $renamed_dn (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.gt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (ref.cast (ref null $box2) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1)))))
      (local.set $i (i32.sub (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "renamed_dn") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $renamed_dn (local.get $a) (local.get $b) (local.get $i) (i32.sub (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $renamed_ahead (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (ref.cast (ref null $box2) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "renamed_ahead") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $renamed_ahead (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $renamed_behind (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (i32.add (local.get $i) (i32.const 1)) (ref.cast (ref null $box2) (array.get $refs (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "renamed_behind") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $renamed_behind (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $unnamed (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs2 (local.get $b) (local.get $i) (array.get $refs2 (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "unnamed") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $unnamed (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $unnamed_clear (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs2 (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "unnamed_clear") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $unnamed_clear (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $past (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.mul (local.get $i) (i32.const 77)))
  (func (export "past") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $past (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $tests (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (if (i32.ge_u (local.get $i) (array.len (local.get $a))) (then (throw $out (local.get $i))))
      (if (i32.ge_u (local.get $i) (array.len (local.get $b))) (then (throw $out (local.get $i))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "tests") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $tests (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $tests_p (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (if (i32.ge_s (local.get $i) (local.get $p)) (then (throw $out (local.get $i))))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "tests_p") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $tests_p (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $cast (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (ref.cast (ref null $box) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "cast") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $cast (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $nonnull (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (ref.as_non_null (array.get $refs (local.get $a) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "nonnull") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $nonnull (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $sums (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $s (i32.add (local.get $s) (local.get $i)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "sums") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $sums (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $xors (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $s (i32.xor (local.get $s) (i32.mul (local.get $i) (i32.const 0x9E3779B1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "xors") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $xors (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $xors64 (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) (local $w i64)
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $w (i64.xor (local.get $w) (i64.mul (i64.extend_i32_u (local.get $i)) (i64.const 0x9E3779B97F4A7C15))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.wrap_i64 (i64.shr_u (local.get $w) (i64.const 20))))
  (func (export "xors64") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $xors64 (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $latest (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (local.set $s (i32.and (local.get $i) (local.get $p)))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.get $s))
  (func (export "latest") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $latest (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $on_condition (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (if (i32.and (local.get $i) (i32.const 3)) (then (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "on_condition") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $on_condition (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $one_of_two (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) (local $v (ref null $box))
    (local.set $v (array.new $box (i32.const 4711) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $a) (local.get $i) (select (result (ref null $box)) (local.get $v) (ref.null $box) (i32.lt_s (local.get $i) (local.get $p))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "one_of_two") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $one_of_two (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $two (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "two") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $two (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $swap (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) (local $t (ref null $box))
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (local.set $t (array.get $refs (local.get $a) (local.get $i)))
      (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $b) (local.get $i)))
      (array.set $refs (local.get $b) (local.get $i) (local.get $t))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "swap") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $swap (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $every2nd (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.shl (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "every2nd") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $every2nd (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  (func $reversed (param $a (ref null $refs)) (param $b (ref null $refs)) (param $i i32) (param $e i32) (param $p i32) (result i32) (local $s i32) 
    (block $x (loop $l
      (br_if $x (i32.eqz (i32.lt_s (local.get $i) (local.get $e))))
      (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (i32.sub (i32.const 89) (local.get $i))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (i32.const 0))
  (func (export "reversed") (param $i i32) (param $n i32) (param $la i32) (param $lb i32) (param $p i32) (result i64)
    (local $a (ref null $refs)) (local $b (ref null $refs)) (local $h i64)
    (local.set $a (call $new (local.get $la) (i32.const 1)))
    (local.set $b (if (result (ref null $refs)) (i32.eq (local.get $lb) (i32.const -2)) (then (local.get $a)) (else (call $new (local.get $lb) (i32.const 3)))))
    (local.set $h (i64.extend_i32_u (block $c (result i32) (try_table (result i32) (catch $out $c)
      (call $reversed (local.get $a) (local.get $b) (local.get $i) (i32.add (local.get $i) (local.get $n)) (local.get $p))))))
    (call $held (local.get $b) (call $held (local.get $a) (local.get $h))))
  ;; ArrayList.remove(0) and add, over and over: what is moved are new objects,
  ;; and ones the collector is moving too
  (func (export "queue") (param $n i32) (param $rounds i32) (result i64) (local $a (ref null $refs)) (local $i i32) (local $r i32) (local $h i64) (local $b (ref null $box))
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (loop $o
      (local.set $b (array.get $refs (local.get $a) (i32.const 0)))
      (local.set $h (call $mix (local.get $h) (call $of (local.get $b))))
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_s (local.get $i) (i32.sub (local.get $n) (i32.const 1))))
        (array.set $refs (local.get $a) (local.get $i) (array.get $refs (local.get $a) (i32.add (local.get $i) (i32.const 1))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
      (array.set $refs (local.get $a) (local.get $i) (array.new $box (i32.mul (local.get $r) (i32.const 0x9E3779B1)) (i32.const 1)))
      (br_if $o (i32.lt_s (local.tee $r (i32.add (local.get $r) (i32.const 1))) (local.get $rounds))))
    (call $held (local.get $a) (local.get $h)))
  ;; a new array a round, and the one before it left to the collector
  (func (export "grow") (param $n i32) (param $rounds i32) (result i64) (local $a (ref null $refs)) (local $b (ref null $refs)) (local $i i32) (local $r i32)
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (loop $o
      (local.set $b (array.new_default $refs (i32.add (local.get $n) (i32.const 1))))
      (local.set $i (i32.const 0))
      (block $x (loop $l
        (br_if $x (i32.ge_s (local.get $i) (local.get $n)))
        (array.set $refs (local.get $b) (local.get $i) (array.get $refs (local.get $a) (local.get $i)))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $l)))
      (array.set $refs (local.get $b) (i32.rem_u (local.get $r) (local.get $n)) (array.new $box (local.get $r) (i32.const 1)))
      (local.set $a (local.get $b))
      (br_if $o (i32.lt_s (local.tee $r (i32.add (local.get $r) (i32.const 1))) (local.get $rounds))))
    (call $held (local.get $a) (i64.const 0)))
  ;; other kinds of references: no nulls among them, and small numbers, which
  ;; are no objects
  (func (export "some") (param $n i32) (result i64) (local $a (ref $some)) (local $b (ref $some)) (local $i i32) (local $h i64)
    (local.set $a (array.new $some (array.new $box (i32.const 1) (i32.const 1)) (local.get $n)))
    (local.set $b (array.new $some (array.new $box (i32.const 2) (i32.const 1)) (local.get $n)))
    (loop $l
      (array.set $some (local.get $a) (local.get $i) (array.new $box (i32.mul (local.get $i) (i32.const 3)) (i32.const 1)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (array.set $some (local.get $b) (local.get $i) (array.get $some (local.get $a) (local.get $i)))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (call $mix (local.get $h) (call $of (array.get $some (local.get $b) (local.get $i)))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  (func $i31s (param $n i32) (result (ref $i31s)) (local $a (ref $i31s)) (local $i i32)
    (local.set $a (array.new_default $i31s (local.get $n)))
    (loop $l
      (array.set $i31s (local.get $a) (local.get $i) (ref.i31 (i32.mul (local.get $i) (i32.const 0x01000193))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $a))
  (func (export "i31s") (param $n i32) (result i64) (local $a (ref null $i31s)) (local $i i32) (local $h i64)
    (local.set $a (call $i31s (local.get $n)))
    (block $x (loop $l
      (br_if $x (i32.ge_s (local.get $i) (i32.sub (local.get $n) (i32.const 1))))
      (array.set $i31s (local.get $a) (local.get $i) (array.get $i31s (local.get $a) (i32.add (local.get $i) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br $l)))
    (local.set $i (i32.const 0))
    (loop $l
      (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (i31.get_u (array.get $i31s (local.get $a) (local.get $i))))))
      (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (local.get $n))))
    (local.get $h))
  ;; an array's length is where these end, so that nothing but the stride of
  ;; what they clear keeps them from being an array.fill
  (func (export "clear_2nd") (param $n i32) (result i64) (local $a (ref null $refs)) (local $i i32)
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 2)))
      (br $l)))
    (call $held (local.get $a) (i64.const 0)))
  (func (export "clear_4th") (param $n i32) (result i64) (local $a (ref null $refs)) (local $i i32)
    (local.set $a (call $new (local.get $n) (i32.const 1)))
    (block $x (loop $l
      (br_if $x (i32.ge_u (local.get $i) (array.len (local.get $a))))
      (array.set $refs (local.get $a) (local.get $i) (ref.null $box))
      (local.set $i (i32.add (local.get $i) (i32.const 4)))
      (br $l)))
    (call $held (local.get $a) (i64.const 0)))
  ;; what array.copy of references does by itself: all of up to 21, to at most
  ;; ten places ahead or behind
  (func (export "moved") (result i64) (local $a (ref null $i31s)) (local $d i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $d
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (call $i31s (i32.const 42)))
        (array.copy $i31s $i31s (local.get $a) (local.get $d) (local.get $a) (i32.const 10) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (i31.get_u (array.get $i31s (local.get $a) (local.get $i))))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 42))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 22))))
      (br_if $d (i32.ne (local.tee $d (i32.add (local.get $d) (i32.const 1))) (i32.const 21))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_i8 (array (mut i8)))
  (func (export "filled_i8") (result i64) (local $a (ref null $x_i8)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_i8 (i32.const 0x01020304) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_i8 (local.get $a) (local.get $f) (i32.const 0x9A8BFCED) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get_u $x_i8 (local.get $a) (local.get $i)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_i16 (array (mut i16)))
  (func (export "filled_i16") (result i64) (local $a (ref null $x_i16)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_i16 (i32.const 0x01020304) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_i16 (local.get $a) (local.get $f) (i32.const 0x9A8BFCED) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get_u $x_i16 (local.get $a) (local.get $i)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_i32 (array (mut i32)))
  (func (export "filled_i32") (result i64) (local $a (ref null $x_i32)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_i32 (i32.const 0x01020304) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_i32 (local.get $a) (local.get $f) (i32.const 0x9A8BFCED) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (array.get $x_i32 (local.get $a) (local.get $i)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_i64 (array (mut i64)))
  (func (export "filled_i64") (result i64) (local $a (ref null $x_i64)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_i64 (i64.const 0x0102030405060708) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_i64 (local.get $a) (local.get $f) (i64.const 0x9A8BFCED1C2D3E4F) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (array.get $x_i64 (local.get $a) (local.get $i))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_f32 (array (mut f32)))
  (func (export "filled_f32") (result i64) (local $a (ref null $x_f32)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_f32 (f32.const 1.5) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_f32 (local.get $a) (local.get $f) (f32.const -3.0625) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.extend_i32_u (i32.reinterpret_f32 (array.get $x_f32 (local.get $a) (local.get $i))))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_f64 (array (mut f64)))
  (func (export "filled_f64") (result i64) (local $a (ref null $x_f64)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_f64 (f64.const 1.5) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_f64 (local.get $a) (local.get $f) (f64.const -3.1) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.reinterpret_f64 (array.get $x_f64 (local.get $a) (local.get $i)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
  ;; array.new and array.fill of up to 35 from each of 17 places
  (type $x_v128 (array (mut v128)))
  (func (export "filled_v128") (result i64) (local $a (ref null $x_v128)) (local $f i32) (local $n i32) (local $i i32) (local $h i64)
    (loop $f
      (local.set $n (i32.const 0))
      (loop $n
        (local.set $a (array.new $x_v128 (v128.const i64x2 1 2) (i32.add (local.get $f) (i32.add (local.get $n) (i32.const 3)))))
        (array.fill $x_v128 (local.get $a) (local.get $f) (v128.const i64x2 0x9A8BFCED1C2D3E4F 0x8172635445362718) (local.get $n))
        (local.set $i (i32.const 0))
        (loop $l
          (local.set $h (call $mix (local.get $h) (i64.xor (i64x2.extract_lane 0 (array.get $x_v128 (local.get $a) (local.get $i))) (i64.mul (i64x2.extract_lane 1 (array.get $x_v128 (local.get $a) (local.get $i))) (i64.const 31)))))
          (br_if $l (i32.ne (local.tee $i (i32.add (local.get $i) (i32.const 1))) (array.len (local.get $a)))))
        (br_if $n (i32.ne (local.tee $n (i32.add (local.get $n) (i32.const 1))) (i32.const 36))))
      (br_if $f (i32.ne (local.tee $f (i32.add (local.get $f) (i32.const 1))) (i32.const 17))))
    (local.get $h))
)
