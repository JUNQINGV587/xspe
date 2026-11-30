;; PARAM.SFO and disc images: lookups, the region table, decrypted and
;; encrypted images, booting the EBOOT.BIN of a disc
(in-package :lps3.loader)

(defconstant elf-at #x50000000)
(defconstant self-at #x51000000)
(defconstant iso-at #x52000000)
(defparameter *cpu* (make-ppu))
(defparameter *disc-key* (hex-octets "00112233445566778899aabbccddeeff"))

;; PARAM.SFO
(let* ((n (make-test-psf #x10000 *test-psf*)))
  (check "psf" (psf-check #x10000 n) 0)
  (let ((e (psf-entry #x10000 "TITLE_ID")))
    (check "psf TITLE_ID" (peek-string (psf-value #x10000 e) (psf-length #x10000 e)) "BLES99999"))
  (check "psf int" (psf-int #x10000 (psf-entry #x10000 "ATTRIBUTE")) #x12)
  (check "psf find" (psf-find #x10000 #x20000 (poke-string #x20000 "TITLE"))
         (psf-entry #x10000 "TITLE"))
  (check "psf missing" (psf-entry #x10000 "BOOTABLE") 0))

(defun test-iso (path &key key)
  (let* ((elf (make-test-elf elf-at))
         (self (make-test-self elf-at self-at :compress t))
         (n (make-test-iso iso-at self-at self :key key)))
    (declare (ignore elf))
    (ref-host-file-put path (peek-vector iso-at n))))

;; a decrypted image: the region table says encrypted, the contents are clear
(test-iso "/test/clear.iso")
(stage-reset)
(let ((h (host-file-open #x20000 (poke-string #x20000 "/test/clear.iso"))))
  (check "iso open" (iso-open h) 0)
  (check "iso regions" (list *iso-regions* (iso-sector-encrypted 23) (iso-sector-encrypted 24)
                             (iso-sector-encrypted 25) (iso-sector-encrypted 26))
         '(3 nil t t nil))
  (check "iso not encrypted" *iso-crypt* 0)
  (check "iso lookup" (iso-lookup #x20000 (poke-string #x20000 "ps3_game/usrdir/eboot.bin")) 0)
  (check "iso EBOOT" *iso-file-lba* 25)
  (check "iso missing" (iso-lookup #x20000 (poke-string #x20000 "PS3_GAME/USRDIR/NOPE.BIN")) ldr-e-notfound)
  (check "iso file as dir" (iso-lookup #x20000 (poke-string #x20000 "PS3_GAME/PARAM.SFO/X")) ldr-e-notfound)
  (host-file-close h))
(check "boot clear iso" (ldr-boot-literal *cpu* "/test/clear.iso") 0)
(check "argv[0]" (peek-string (mem-read 64 (aref (ppu-gpr *cpu*) 4)) 35) "/dev_bdvd/PS3_GAME/USRDIR/EBOOT.BIN")

;; an encrypted image: without, with a wrong and with the right disc key
(test-iso "/test/enc.iso" :key *disc-key*)
(check "encrypted, no key" (ldr-boot-literal *cpu* "/test/enc.iso") ldr-e-nokey)
(setq *ref-disc-key* (hex-octets "ffeeddccbbaa99887766554433221100"))
(check "encrypted, wrong key" (ldr-boot-literal *cpu* "/test/enc.iso") ldr-e-decrypt)
(setq *ref-disc-key* *disc-key*)
(check "encrypted, key" (ldr-boot-literal *cpu* "/test/enc.iso") 0)
(ldr-run *cpu* 1000) (ldr-run *cpu* 1000) (ldr-run *cpu* 1000)
(check "exit" (list *run-stop* (aref (ppu-gpr *cpu*) 31)) (list run-exit 5))
