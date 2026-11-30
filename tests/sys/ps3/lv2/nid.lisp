;; SHA-1 (FIPS 180-4 vectors and padding edges) and NIDs of well-known
;; functions, checked against the NIDs RPCS3's tables list for them.

(in-package :sys.ps3.lv2)

(check "sha1 empty" (sha1-hex "") "da39a3ee5e6b4b0d3255bfef95601890afd80709")
(check "sha1 abc" (sha1-hex "abc") "a9993e364706816aba3e25717850c26c9cd0d89d")
(check "sha1 448 bits" (sha1-hex "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")
       "84983e441c3bd26ebaae4aa1f95129e5e54670f1")
(flet ((as (n) (coerce (loop repeat n collect #\a) 'string)))
  (check "sha1 55a" (sha1-hex (as 55)) "c1c8bbdc22796e28c0e15163d20899b65621d65a")
  (check "sha1 56a" (sha1-hex (as 56)) "c2db330f6083854c99d4b5bfb6e8f29f201be699")
  (check "sha1 64a" (sha1-hex (as 64)) "0098ba824b5c16427bd7a1122a5a442a25ec644d")
  (check "sha1 1000a" (sha1-hex (as 1000)) "291e9a6c66994949b57ba5e650361e98fc36b1ba"))

(dolist (e '(("sys_initialize_tls" #x744680A2)
             ("sys_process_exit" #xE6F2C1E7)
             ("sys_lwmutex_create" #x2F85C0EF)
             ("sys_lwmutex_lock" #x1573DC3F)
             ("sys_lwmutex_unlock" #x1BC200F4)
             ("sys_lwmutex_trylock" #xAEB78725)
             ("sys_lwmutex_destroy" #xC3476D0C)
             ("sys_ppu_thread_create" #x24A1EA07)
             ("sys_ppu_thread_exit" #xAFF080A4)
             ("sys_ppu_thread_get_id" #x350D454E)
             ("sys_time_get_system_time" #x8461E528)
             ("sys_process_is_stack" #x4F7172C9)
             ("sys_spinlock_lock" #xA285139D)
             ("__tls_get_addr" #x8CFEF376)
             ("_sys_printf" #x9F04F7AF)
             ("_sys_memset" #x68B9B011)
             ("_sys_strlen" #x2D36462B)
             ("memcpy" #x831D70A5)
             ("printf" #xC01D9F97)
             ("malloc" #x759E0635)))
  (check (first e) (hexs (compute-nid (first e))) (hexs (second e))))

;; the NID macro is a compile-time constant
(check "nid macro" (nid "sys_initialize_tls") #x744680A2)
