;;;; package.lisp - the LIB package: file formats, codecs and the pieces any machine may use.
;;;; SPDX-License-Identifier: GPL-3.0-or-later

(defpackage :lib
  (:use :cl :core)
  (:export
    ;; status codes, the log, staging, guest bytes (util.lisp)
    #:fmt-ok #:fmt-e-io #:fmt-e-format #:fmt-e-nokey #:fmt-e-decrypt #:fmt-e-inflate #:fmt-e-space
    #:fmt-e-unsupported #:fmt-e-notfound #:*fmt-verbose* #:say #:say-on
    #:stage-base #:stage-size #:*stage-top* #:stage-reset #:stage-alloc
    #:path-name-start #:define-save-file #:cstr-len #:guest-zero #:guest-move #:le16 #:le32 #:bytes= #:put-literal #:upcase8
    #:bytes-equal-ci #:put-table
    ;; a machine's event slots (sched.lisp), its picture's hash and show (picture.lisp)
    #:define-event-slots #:run-until-frame-end #:define-picture-hash #:define-picture-show #:picture-frame-end
    ;; structs in guest memory (gstruct.lisp)
    #:define-guest-struct #:guest-sizeof #:guest-offset #:guest-ref #:guest-set
    ;; host files, the console, the command line (hosts.lisp)
    #:host-file-enoent #:host-file-ebadf #:host-file-eio #:host-file-emfile
    #:*ref-host-files* #:*ref-host-handles* #:*ref-host-args* #:ref-octets #:ref-host-file-put
    #:ref-host-file-slurp #:ref-host-string #:ref-host-file
    #:media-mp3 #:media-atrac3 #:media-atrac3plus #:host-media-unbuilt #:host-media-unknown #:host-media-full
    #:host-media-invalid #:host-media-open #:host-media-open-config #:host-media-close #:host-media-put #:host-media-decode
    #:host-media-channels #:host-media-sample #:media-jpeg #:media-atrac9 #:media-aac #:media-h264 #:media-pixel-argb #:media-pixel-rgba
    #:host-media-input #:host-media-width #:host-media-height #:host-media-image
    #:media-pixel-rgb #:media-pixel-grey #:host-media-components #:host-media-color #:media-color-other
    #:media-color-grey #:media-color-ycbcr #:media-color-rgb
    #:host-file-open #:host-file-size #:host-file-read #:host-file-close #:host-write-bytes #:host-arg #:arg-file-load
    ;; pads and the audio sink (hosts.lisp)
    #:host-pad-state #:pad-map #:audio-put #:host-pad-axes #:host-pointer #:host-file-dirent #:host-audio-block #:host-audio-period
    #:*ref-audio-blocks* #:*ref-audio-periods* #:*ref-audio-sum*
    ;; AES (aes.lisp)
    #:*aes-iv* #:aes-set-key #:aes-set-key-table #:aes-set-iv #:aes-set-iv-table #:aes-set-iv-zero
    #:aes-set-iv-sector #:aes-ecb-encrypt #:aes-ecb-decrypt #:aes-cbc-encrypt #:aes-cbc-decrypt #:aes-ctr #:aes-xts
    ;; zlib and DEFLATE (inflate.lisp)
    #:inflate #:adler32 #:crc32 #:zlib-inflate
    ;; PNG (png.lisp)
    #:png-parse #:png-raw-size #:png-decode #:png-crc #:*png-width* #:*png-height* #:*png-depth*
    #:*png-ctype* #:*png-interlace* #:*png-idat-size* #:*png-chunks-head* #:*png-chunks* #:*png-text*
    #:*png-unknown*
    ;; SHA-1, at compile time (sha1.lisp)
    #:sha1-bytes #:string-octets #:sha1-hex
    ;; SHA-1 at run time, HMAC-SHA1, AES-CMAC (mac.lisp)
    #:sha1-start #:sha1-byte #:sha1-guest #:sha1-finish #:sha1-finish-guest #:sha1-set-state #:sha1-save-state #:hmac-sha1 #:aes-cmac
    ;; SHA-256, at run time (sha256.lisp)
    #:sha256-init #:sha256-block #:sha256-message
    ;; ELF64 (elf.lisp)
    #:elf-magic #:pt-load #:pt-tls #:et-exec #:em-ppc64 #:elf64-shdr-size #:elf64-ehdr #:elf64-phdr
    #:*elf-low* #:*elf-high* #:elf-check #:elf-phdr #:elf-load-segments
    ;; Java class files (jclass.lisp)
    #:jclass-magic #:jclass-parse #:*jclass-end* #:jclass-cp-offset #:jclass-utf8= #:ju8 #:ju16 #:ju32
    #:jclass-ix-minor #:jclass-ix-major #:jclass-ix-cpcount #:jclass-ix-access #:jclass-ix-this #:jclass-ix-super
    #:jclass-ix-ninterfaces #:jclass-ix-interfaces #:jclass-ix-nfields #:jclass-ix-fields #:jclass-ix-nmethods
    #:jclass-ix-methods #:jclass-ix-cp #:jclass-ix-size #:jclass-field-size #:jclass-f-access #:jclass-f-name
    #:jclass-f-desc #:jclass-f-const #:jclass-method-size #:jclass-m-access #:jclass-m-name #:jclass-m-desc
    #:jclass-m-hascode #:jclass-m-maxstack #:jclass-m-maxlocals #:jclass-m-codelen #:jclass-m-code #:jclass-m-nxtab
    #:jclass-m-xtab #:jclass-m-smt #:jclass-m-smtlen
    ;; the network state (net.lisp)
    #:+net-sockets+ #:+net-fail+ #:+net-mode-off+ #:+net-mode-loop+ #:+net-mode-lan+ #:+net-mode-host+ #:+net-off+ #:+net-loop+ #:+net-inet+
    #:+net-inet6+ #:+net-stream+ #:+net-dgram+ #:+net-raw+ #:+net-sol-socket+ #:+net-sol-ip+ #:+net-sol-tcp+
    #:+net-sol-ipv6+ #:+net-msg-peek+ #:+net-pollin+ #:+net-pollpri+ #:+net-pollout+ #:+net-pollerr+
    #:+net-pollhup+ #:+net-pollnval+ #:+net-opt-unknown+ #:+net-opt-int+ #:+net-opt-linger+ #:+net-opt-addr4+
    #:+net-opt-mreq+ #:+net-opt-mreq6+ #:+net-opt-rcvtimeo+ #:+net-opt-sndtimeo+ #:+net-opt-type+
    #:+net-opt-protocol+ #:+net-opt-domain+ #:+net-opt-acceptconn+ #:+net-opt-error+ #:+net-opt-noop+
    #:+net-poll-most+ #:*net-mode* #:*net-error* #:*net-changes* #:*net-opt-value* #:*net-opt-usec*
    #:*net-bind-a4* #:*net-family* #:*net-port* #:*net-sub* #:*net-a4* #:*net-a6-hi* #:*net-a6-lo* #:*net-flow* #:*net-scope*
    #:*net-poll-id* #:*net-poll-want* #:*net-poll-got* #:*net-poll-count*
    #:net-changed #:net-socket-p #:net-domain #:net-type #:net-proto #:net-nonblock #:net-set-nonblock
    #:net-rcvtimeo #:net-sndtimeo #:net-addr-none #:net-addr-v4 #:net-addr-v6 #:net-v4-mapped-p #:net-v4
    #:net-addr-any-p #:net-addr-loopback-p #:net-addr-multicast-p #:net-addr-broadcast-p #:net-addr-lan-p
    #:net-reset #:net-open #:net-close #:net-bind #:net-connect #:net-listen #:net-accept #:net-send #:net-recv
    #:net-shutdown #:net-name #:net-peer-name #:net-pending #:net-events #:net-opt-kind #:net-timeval
    #:net-setopt #:net-set-linger #:net-linger-secs #:net-set-timeo #:net-getopt #:net-poll-clear
    #:net-poll-add #:net-poll #:*net-raw-lost* #:net-raw-p
    ;; the loopback network (loopnet.lisp), the state's loop backend
    #:+loopnet-sockets+ #:+loopnet-stream+ #:+loopnet-dgram+ #:+loopnet-fail+ #:+loopnet-loopback+
    #:*loopnet-error* #:*loopnet-addr* #:*loopnet-port* #:*loopnet-changes* #:loopnet-reset #:loopnet-socket-p
    #:loopnet-type #:loopnet-open #:loopnet-bind #:loopnet-name #:loopnet-peer-name #:loopnet-listen
    #:loopnet-connect #:loopnet-accept #:loopnet-send #:loopnet-recv #:loopnet-shutdown #:loopnet-close
    #:loopnet-poll #:loopnet-pending
    ;; the host backend (nethost.lisp)
    #:+net-host+ #:*net-host-calls* #:net-host-p #:net-tick #:net-loaded
    #:net-iface #:*net-iface* #:+net-iface-size+
    ;; the names (netdns.lisp)
    #:+eai-again+ #:+eai-fail+ #:+eai-nodata+ #:+eai-noname+ #:+eai-service+
    #:+ai-passive+ #:+ai-canonname+ #:+ai-numerichost+ #:+net-names+ #:+net-name-max+
    #:*net-name* #:*net-name-len* #:*net-addrs* #:*net-naddr* #:net-resolve #:net-rname #:define-net-bytes
    ;; ISO 9660 (iso.lisp)
    #:iso-sector #:*iso-raw-size* #:*iso-raw-skip* #:*iso-handle* #:*iso-sectors* #:*iso-buf* #:*iso-root-lba* #:*iso-root-size*
    #:*iso-joliet-wanted* #:*iso-joliet*
    #:*iso-file-lba* #:*iso-file-size* #:*iso-file-dir* #:*iso-rec-size*
    #:iso-read-raw #:iso-read #:iso-next-record #:iso-extents-size #:iso-find-in-dir #:iso-lookup
    #:iso-lookup-literal #:iso-attach #:iso-read-volume #:iso-volume-name-length
    ;; XDVDFS, the Xbox's discs (xdvdfs.lisp)
    #:xdvd-sector #:xdvd-attr-dir #:*xdvd-handle* #:*xdvd-root-lba* #:*xdvd-root-size* #:*xdvd-file-lba*
    #:*xdvd-file-size* #:*xdvd-file-attr* #:*xdvd-name* #:*xdvd-name-len* #:xdvd-attach #:xdvd-find
    #:xdvd-lookup #:xdvd-entry #:xdvd-read))
