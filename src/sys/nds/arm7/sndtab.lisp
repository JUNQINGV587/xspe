;;;; sndtab.lisp - the HLE sound driver's tables and state: the SDK's volume, pitch and modulation tables, its sixteen channels, sixteen sequences, thirty-two tracks.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;; Copyright 2016-2022 melonDS team
;;;; Copyright 2026 the ScarletNX contributors
;;;;
;;;; [SCARLETNX-NDS] src/nds/hle/sound.c, which ports melonDS's
;;;; HLE_Retail/Sound_Nitro.cpp (melonHLE at b42e2f4, GPL-3.0-or-later): its
;;;; tables are the SDK's own numbers (the volume in decibel steps, the
;;;; pitch's 768 steps an octave, a quarter of the LFO's sine, and the volume
;;;; table of the BIOS's GetVolumeTable), copied here. The C structures are
;;;; arrays by field, one element per channel, sequence or track; a link (a
;;;; channel's track, the next channel of a track's list, a track's first
;;;; channel) is an index, -1 for none. Each field keeps its C type's width
;;;; where it is stored (S8!, S16!, U8!, U16!).

(in-package :sys.nds)

(defmacro u8! (x) `(ldb (byte 8 0) ,x))
(defmacro u16! (x) `(ldb (byte 16 0) ,x))
(defmacro s8! (x) `(sext 8 (ldb (byte 8 0) ,x)))
(defmacro s16! (x) `(sext 16 (ldb (byte 16 0) ,x)))

(declaim (type (simple-array s32 (128)) *snd-base-volume-table*))
(defparameter *snd-base-volume-table*
  (make-array 128 :element-type '(signed-byte 32) :initial-contents '(
    -32768 -722 -721 -651 -601 -562 -530 -503 -480 -460 -442 -425 -410 -396 -383 -371
    -360 -349 -339 -330 -321 -313 -305 -297 -289 -282 -276 -269 -263 -257 -251 -245
    -239 -234 -229 -224 -219 -214 -210 -205 -201 -196 -192 -188 -184 -180 -176 -173
    -169 -165 -162 -158 -155 -152 -149 -145 -142 -139 -136 -133 -130 -127 -125 -122
    -119 -116 -114 -111 -109 -106 -103 -101 -99 -96 -94 -91 -89 -87 -85 -82
    -80 -78 -76 -74 -72 -70 -68 -66 -64 -62 -60 -58 -56 -54 -52 -50
    -49 -47 -45 -43 -42 -40 -38 -36 -35 -33 -31 -30 -28 -27 -25 -23
    -22 -20 -19 -17 -16 -14 -13 -11 -10 -8 -7 -6 -4 -3 -1 0)))

(declaim (type (simple-array s32 (33)) *snd-modulation-table*))
(defparameter *snd-modulation-table*
  (make-array 33 :element-type '(signed-byte 32) :initial-contents '(
    0 6 12 19 25 31 37 43 49 54 60 65 71 76 81 85
    90 94 98 102 106 109 112 115 117 120 122 123 125 126 126 127
    127)))

(declaim (type (simple-array u32 (724)) *snd-swi-volume-table*))
(defparameter *snd-swi-volume-table*
  (make-array 724 :element-type '(unsigned-byte 32) :initial-contents '(
    0 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
    1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
    1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
    1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
    1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
    1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1
    2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2
    2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2
    2 2 2 2 2 2 2 2 2 2 2 2 2 3 3 3
    3 3 3 3 3 3 3 3 3 3 3 3 3 3 3 3
    3 3 3 3 3 3 3 3 3 3 4 4 4 4 4 4
    4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4
    5 5 5 5 5 5 5 5 5 5 5 5 5 5 5 5
    5 6 6 6 6 6 6 6 6 6 6 6 6 6 6 6
    7 7 7 7 7 7 7 7 7 7 7 7 8 8 8 8
    8 8 8 8 8 8 8 9 9 9 9 9 9 9 9 9
    9 10 10 10 10 10 10 10 10 11 11 11 11 11 11 11
    11 12 12 12 12 12 12 12 12 13 13 13 13 13 13 14
    14 14 14 14 14 14 15 15 15 15 15 16 16 16 16 16
    16 17 17 17 17 17 18 18 18 18 18 19 19 19 19 20
    20 20 20 20 21 21 21 21 22 22 22 22 23 23 23 24
    24 24 24 25 25 25 25 26 26 26 27 27 27 28 28 28
    29 29 29 30 30 30 31 31 31 32 32 32 33 33 34 34
    34 35 35 36 36 36 37 37 38 38 39 39 39 40 40 41
    41 42 42 43 43 44 44 45 45 46 46 47 47 48 49 49
    50 50 51 51 52 53 53 54 54 55 56 56 57 58 58 59
    60 60 61 62 63 63 64 65 66 66 67 68 69 69 70 71
    72 73 74 74 75 76 77 78 79 80 81 82 82 83 84 85
    86 87 88 89 90 91 93 94 95 96 97 98 99 100 101 103
    104 105 106 107 109 110 111 113 114 115 117 118 119 121 122 123
    125 126 127 32 33 33 33 34 34 35 35 35 36 36 37 37
    38 38 38 39 39 40 40 41 41 42 42 43 43 44 44 45
    45 46 46 47 47 48 48 49 49 50 51 51 52 52 53 54
    54 55 55 56 57 57 58 59 59 60 61 62 62 63 64 64
    65 66 67 67 68 69 70 71 71 72 73 74 75 76 77 77
    78 79 80 81 82 83 84 85 86 87 88 89 90 91 92 93
    94 95 96 98 99 100 101 102 103 105 106 107 108 109 111 112
    113 115 116 117 119 120 121 123 124 126 126 64 65 66 67 67
    68 69 70 71 71 72 73 74 75 76 76 77 78 79 80 81
    82 83 84 85 86 87 88 89 90 91 92 93 94 95 96 97
    98 100 101 102 103 104 105 107 108 109 110 112 113 114 116 117
    118 120 121 123 124 125 126 64 65 66 66 67 68 69 70 70
    71 72 73 74 75 75 76 77 78 79 80 81 82 83 84 85
    86 87 88 89 90 91 92 93 94 95 96 97 98 99 101 102
    103 104 105 106 108 109 110 111 113 114 115 117 118 119 121 122
    124 125 126 127)))

(declaim (type (simple-array u32 (768)) *snd-swi-pitch-table*))
(defparameter *snd-swi-pitch-table*
  (make-array 768 :element-type '(unsigned-byte 32) :initial-contents '(
    0 59 118 178 237 296 356 415 475 535 594 654 714 773 833 893
    953 1013 1073 1134 1194 1254 1314 1375 1435 1496 1556 1617 1677 1738 1799 1859
    1920 1981 2042 2103 2164 2225 2287 2348 2409 2471 2532 2593 2655 2716 2778 2840
    2902 2963 3025 3087 3149 3211 3273 3335 3397 3460 3522 3584 3647 3709 3772 3834
    3897 3960 4022 4085 4148 4211 4274 4337 4400 4463 4526 4590 4653 4716 4780 4843
    4907 4971 5034 5098 5162 5226 5289 5353 5417 5481 5546 5610 5674 5738 5803 5867
    5932 5996 6061 6125 6190 6255 6320 6384 6449 6514 6579 6645 6710 6775 6840 6906
    6971 7037 7102 7168 7233 7299 7365 7431 7496 7562 7628 7694 7761 7827 7893 7959
    8026 8092 8159 8225 8292 8358 8425 8492 8559 8626 8693 8760 8827 8894 8961 9028
    9096 9163 9230 9298 9366 9433 9501 9569 9636 9704 9772 9840 9908 9976 10045 10113
    10181 10250 10318 10386 10455 10524 10592 10661 10730 10799 10868 10937 11006 11075 11144 11213
    11283 11352 11421 11491 11560 11630 11700 11769 11839 11909 11979 12049 12119 12189 12259 12330
    12400 12470 12541 12611 12682 12752 12823 12894 12965 13036 13106 13177 13249 13320 13391 13462
    13533 13605 13676 13748 13819 13891 13963 14035 14106 14178 14250 14322 14394 14467 14539 14611
    14684 14756 14829 14901 14974 15046 15119 15192 15265 15338 15411 15484 15557 15630 15704 15777
    15850 15924 15997 16071 16145 16218 16292 16366 16440 16514 16588 16662 16737 16811 16885 16960
    17034 17109 17183 17258 17333 17408 17483 17557 17633 17708 17783 17858 17933 18009 18084 18160
    18235 18311 18387 18462 18538 18614 18690 18766 18842 18918 18995 19071 19147 19224 19300 19377
    19454 19530 19607 19684 19761 19838 19915 19992 20070 20147 20224 20302 20379 20457 20534 20612
    20690 20768 20846 20924 21002 21080 21158 21236 21315 21393 21472 21550 21629 21708 21786 21865
    21944 22023 22102 22181 22260 22340 22419 22498 22578 22658 22737 22817 22897 22977 23056 23136
    23216 23297 23377 23457 23537 23618 23698 23779 23860 23940 24021 24102 24183 24264 24345 24426
    24507 24589 24670 24752 24833 24915 24996 25078 25160 25242 25324 25406 25488 25570 25652 25735
    25817 25900 25982 26065 26148 26230 26313 26396 26479 26562 26645 26729 26812 26895 26979 27062
    27146 27230 27313 27397 27481 27565 27649 27733 27818 27902 27986 28071 28155 28240 28324 28409
    28494 28579 28664 28749 28834 28919 29005 29090 29175 29261 29346 29432 29518 29604 29690 29776
    29862 29948 30034 30120 30207 30293 30380 30466 30553 30640 30727 30814 30900 30988 31075 31162
    31249 31337 31424 31512 31599 31687 31775 31863 31951 32039 32127 32215 32303 32392 32480 32568
    32657 32746 32834 32923 33012 33101 33190 33279 33369 33458 33547 33637 33726 33816 33906 33995
    34085 34175 34265 34355 34446 34536 34626 34717 34807 34898 34988 35079 35170 35261 35352 35443
    35534 35626 35717 35808 35900 35991 36083 36175 36267 36359 36451 36543 36635 36727 36820 36912
    37004 37097 37190 37282 37375 37468 37561 37654 37747 37841 37934 38028 38121 38215 38308 38402
    38496 38590 38684 38778 38872 38966 39061 39155 39250 39344 39439 39534 39629 39724 39819 39914
    40009 40104 40200 40295 40391 40486 40582 40678 40774 40870 40966 41062 41158 41255 41351 41448
    41544 41641 41738 41835 41932 42029 42126 42223 42320 42418 42515 42613 42710 42808 42906 43004
    43102 43200 43298 43396 43495 43593 43692 43790 43889 43988 44087 44186 44285 44384 44483 44583
    44682 44781 44881 44981 45081 45180 45280 45381 45481 45581 45681 45782 45882 45983 46083 46184
    46285 46386 46487 46588 46690 46791 46892 46994 47095 47197 47299 47401 47503 47605 47707 47809
    47912 48014 48117 48219 48322 48425 48528 48631 48734 48837 48940 49044 49147 49251 49354 49458
    49562 49666 49770 49874 49978 50082 50187 50291 50396 50500 50605 50710 50815 50920 51025 51131
    51236 51341 51447 51552 51658 51764 51870 51976 52082 52188 52295 52401 52507 52614 52721 52827
    52934 53041 53148 53256 53363 53470 53578 53685 53793 53901 54008 54116 54224 54333 54441 54549
    54658 54766 54875 54983 55092 55201 55310 55419 55529 55638 55747 55857 55966 56076 56186 56296
    56406 56516 56626 56736 56847 56957 57068 57179 57289 57400 57511 57622 57734 57845 57956 58068
    58179 58291 58403 58515 58627 58739 58851 58964 59076 59189 59301 59414 59527 59640 59753 59866
    59979 60092 60206 60319 60433 60547 60661 60774 60889 61003 61117 61231 61346 61460 61575 61690
    61805 61920 62035 62150 62265 62381 62496 62612 62727 62843 62959 63075 63191 63308 63424 63540
    63657 63774 63890 64007 64124 64241 64358 64476 64593 64711 64828 64946 65064 65182 65300 65418)))

;;; ---- the state ------------------------------------------------------------------------------------------

(defmacro snd-u (name n init)
  `(progn (declaim (type (simple-array u32 (,n)) ,name))
          (defparameter ,name (make-array ,n :element-type 'u32 :initial-element ,init))))
(defmacro snd-s (name n init)
  `(progn (declaim (type (simple-array s32 (,n)) ,name))
          (defparameter ,name (make-array ,n :element-type 's32 :initial-element ,init))))

;; the channels (SndChannel)
(snd-u *c-type* 16 0)                    ; 0 wave, 1 PSG, 2 noise
(snd-u *c-phase* 16 0)                   ; the envelope: 0 attack, 1 decay, 2 sustain, 3 release
(snd-u *c-flags* 16 0)                   ; 0 on, 1 started, 2 the sweep by tick, 3 set up, 4 stop, 5 frequency, 6 volume, 7 pan
(snd-u *c-panb1* 16 0)
(snd-u *c-freqb1* 16 0)
(snd-s *c-volb1* 16 0)
(snd-u *c-freqb2* 16 0)
(snd-u *c-volb2* 16 0)
(snd-s *c-panb2* 16 0)
(snd-s *c-panb3* 16 0)
(snd-s *c-volb3* 16 0)
(snd-s *c-freqb3* 16 0)
(snd-s *c-basevol* 16 0)
(snd-s *c-frpos* 16 0)
(snd-s *c-frlen* 16 0)
(snd-u *c-attack* 16 0)
(snd-u *c-sustain* 16 0)
(snd-u *c-decay* 16 0)
(snd-u *c-release* 16 0)
(snd-u *c-prio* 16 0)
(snd-u *c-pan* 16 0)
(snd-u *c-vol* 16 0)
(snd-u *c-voldiv* 16 0)
(snd-u *c-freq* 16 0)
(snd-u *c-modtype* 16 0)
(snd-u *c-modspeed* 16 0)
(snd-u *c-moddepth* 16 0)
(snd-u *c-modrange* 16 0)
(snd-u *c-moddelay* 16 0)
(snd-u *c-modc1* 16 0)
(snd-u *c-modc2* 16 0)
(snd-s *c-frtarget* 16 0)
(snd-s *c-notelen* 16 0)
(snd-u *c-format* 16 0)
(snd-u *c-repeat* 16 0)
(snd-u *c-swavfreq* 16 0)
(snd-u *c-looppos* 16 0)
(snd-u *c-length* 16 0)
(snd-u *c-addr* 16 0)
(snd-u *c-linked* 16 0)
(snd-s *c-track* 16 -1)
(snd-s *c-next* 16 -1)
(snd-u *chan-volume* 16 0)               ; the volume and pan last set up, before the surround and the master pan
(snd-u *chan-pan* 16 0)

;; the sequences (SndSequence): their tracks 16 a sequence, FFh none
(snd-u *q-flags* 16 0)                   ; 0 on, 1 started, 2 paused
(snd-u *q-pan* 16 0)
(snd-u *q-vol* 16 0)
(snd-s *q-unk06* 16 0)
(snd-u *q-tracks* 256 #xFF)
(snd-u *q-tempo* 16 0)
(snd-u *q-unk1a* 16 0)
(snd-u *q-tick* 16 0)
(snd-u *q-sbnk* 16 0)

;; the tracks (SndTrack)
(snd-u *t-flags* 32 0)                   ; 0 in use, 1 note-wait, 2 muted, 3 tie, 4 ended, 5 portamento, 6 the condition, 7 its channel mask set
(snd-u *t-unk01* 32 0)
(snd-u *t-instr* 32 0)
(snd-u *t-vol* 32 0)
(snd-u *t-expr* 32 0)
(snd-s *t-bend* 32 0)
(snd-u *t-bendrange* 32 0)
(snd-s *t-pan* 32 0)
(snd-s *t-unk09* 32 0)
(snd-s *t-unk0a* 32 0)
(snd-s *t-freq* 32 0)
(snd-u *t-attack* 32 0)
(snd-u *t-decay* 32 0)
(snd-u *t-sustain* 32 0)
(snd-u *t-release* 32 0)
(snd-u *t-prio* 32 0)
(snd-s *t-transpose* 32 0)
(snd-s *t-unk14* 32 0)
(snd-u *t-porta* 32 0)
(snd-s *t-sweep* 32 0)
(snd-u *t-modtype* 32 0)
(snd-u *t-modspeed* 32 0)
(snd-u *t-moddepth* 32 0)
(snd-u *t-modrange* 32 0)
(snd-u *t-moddelay* 32 0)
(snd-u *t-chanmask* 32 0)
(snd-s *t-rest* 32 0)
(snd-u *t-notebuf* 32 0)
(snd-u *t-addr* 32 0)
(snd-u *t-loopaddr* 96 0)                ; 3 a track
(snd-u *t-loopcount* 96 0)
(snd-u *t-looplevel* 32 0)
(snd-s *t-chans* 32 -1)

(declaim (type u32 *snd-shared* *snd-counter*) (type s32 *master-pan* *surround-decay*) (type u8 *snd-version*))
(defparameter *snd-shared* 0)            ; the block shared with the game's library
(defparameter *snd-counter* 0)           ; the driver's random numbers
(defparameter *master-pan* -1)
(defparameter *surround-decay* 0)
(defparameter *snd-version* 0)           ; 0 regular, 1 early (SM64DS's), 2 three short, 3 two short

(defun snd-state-reset ()
  (dotimes (i 16)
    (setf (aref *c-type* i) 0 (aref *c-phase* i) 0 (aref *c-flags* i) 0 (aref *c-panb1* i) 0 (aref *c-freqb1* i) 0
          (aref *c-volb1* i) 0 (aref *c-freqb2* i) 0 (aref *c-volb2* i) 0 (aref *c-panb2* i) 0 (aref *c-panb3* i) 0
          (aref *c-volb3* i) 0 (aref *c-freqb3* i) 0 (aref *c-basevol* i) 0 (aref *c-frpos* i) 0 (aref *c-frlen* i) 0
          (aref *c-attack* i) 0 (aref *c-sustain* i) 0 (aref *c-decay* i) 0 (aref *c-release* i) 0 (aref *c-prio* i) 0
          (aref *c-pan* i) 0 (aref *c-vol* i) 0 (aref *c-voldiv* i) 0 (aref *c-freq* i) 0 (aref *c-modtype* i) 0
          (aref *c-modspeed* i) 0 (aref *c-moddepth* i) 0 (aref *c-modrange* i) 0 (aref *c-moddelay* i) 0
          (aref *c-modc1* i) 0 (aref *c-modc2* i) 0 (aref *c-frtarget* i) 0 (aref *c-notelen* i) 0
          (aref *c-format* i) 0 (aref *c-repeat* i) 0 (aref *c-swavfreq* i) 0 (aref *c-looppos* i) 0
          (aref *c-length* i) 0 (aref *c-addr* i) 0 (aref *c-linked* i) 0 (aref *c-track* i) -1 (aref *c-next* i) -1
          (aref *chan-volume* i) 0 (aref *chan-pan* i) 0)
    (setf (aref *q-flags* i) 0 (aref *q-pan* i) 0 (aref *q-vol* i) 0 (aref *q-unk06* i) 0 (aref *q-tempo* i) 0
          (aref *q-unk1a* i) 0 (aref *q-tick* i) 0 (aref *q-sbnk* i) 0)
    (dotimes (k 16) (setf (aref *q-tracks* (+ (* i 16) k)) #xFF)))
  (dotimes (i 32)
    (setf (aref *t-flags* i) 0 (aref *t-addr* i) 0 (aref *t-notebuf* i) 0 (aref *t-chans* i) -1 (aref *t-looplevel* i) 0
          (aref *t-rest* i) 0))
  (setq *snd-shared* 0 *snd-counter* 0 *master-pan* -1 *surround-decay* 0)
  nil)
