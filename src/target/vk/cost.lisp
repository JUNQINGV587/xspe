;;;; cost.lisp - what Vulkan commands cost, and the cheapest way to make a state change.
;;;; SPDX-License-Identifier: GPL-3.0-or-later
;;;;
;;;; Every command has a cost class; *VK-COST-CLASSES* gives each class a
;;;; relative cost (the unit is one dynamic-state command recorded into a
;;;; command buffer). The numbers are rough, and meant to be tuned per
;;;; driver: *VK-COST-HOOK*, when set, is called as (hook command class
;;;; default) and returns the cost to use.
;;;;
;;;;   :dynamic   vkCmdSet*: a few words in the command buffer
;;;;   :bind      vertex, index and descriptor binds
;;;;   :draw      draws, clears, copies (actions)
;;;;   :pipeline  vkCmdBindPipeline: the GPU's whole state block reloads
;;;;   :pass      begin/end rendering: attachment loads, stores, barriers
;;;;   :create    vkCreateGraphicsPipelines: shader compilation, milliseconds
;;;;   :other     everything else
;;;;
;;;; A DEFVK's (:cost class) wins; otherwise the class follows from the
;;;; registry: vkCmdBind* is :bind, a command of a dynamic state :dynamic,
;;;; vkCreate*Pipelines :create, a render pass begin/end :pass, a command
;;;; whose tasks include action :draw.
;;;;
;;;; VK-STATE-CHANGE-PLAN is the decision the RSX translation makes for each
;;;; state change: given the fields that change and the dynamic states of the
;;;; bound pipeline, the cheapest commands that make the change, or a
;;;; pipeline switch (and, if no cached pipeline has the new state, a
;;;; pipeline creation).

(in-package :lps3.vk)

(defparameter *vk-cost-classes*
  '((:dynamic . 1) (:bind . 2) (:draw . 4) (:other . 4) (:pipeline . 25) (:pass . 60) (:create . 100000)))

(defvar *vk-cost-hook* nil "nil, or a function (command class default-cost) -> cost")

(defun vk-dynamic-command-p (name)
  (let ((key (vk-key name)))
    (some (lambda (d) (string= (vk-key (cdr d)) key)) (vk-dynamic-list))))

(defun vk-cost-class (name)
  (let* ((c (vk-find-command name)) (n (vkc-name c)) (tasks (or (vkc-tasks c) "")))
    (flet ((starts (prefix) (and (>= (length n) (length prefix)) (string= prefix (subseq n 0 (length prefix))))))
      (or (getf (vkc-sem c) :cost)
          (cond ((string= n "vkCmdBindPipeline") :pipeline)
                ((starts "vkCmdBind") :bind)
                ((vk-dynamic-command-p n) :dynamic)
                ((and (starts "vkCreate") (search "Pipelines" n)) :create)
                ((or (starts "vkCmdBeginRender") (starts "vkCmdEndRender")) :pass)
                ((search "action" tasks) :draw)
                (t :other))))))

(defun vk-cost (name)
  "the relative cost of one call of command NAME"
  (let* ((class (vk-cost-class name))
         (default (or (cdr (assoc class *vk-cost-classes*)) 4)))
    (if *vk-cost-hook* (funcall *vk-cost-hook* (vkc-name (vk-find-command name)) class default) default)))

(defun vk-field-writers (group field)
  "the commands with semantics whose DEFVK assigns (gs GROUP ... FIELD)"
  (let ((key (list (symbol-name group) (symbol-name field))) (out nil))
    (dolist (c *vk-command-list* (nreverse out))
      (when (and (vkc-sem c)
                 (member key (mapcar (lambda (w) (mapcar #'symbol-name w)) (getf (vkc-sem c) :writes))
                         :test #'equal))
        (push (vkc-name c) out)))))

(defun vk-command-dynamic-state (name)
  "the VK_DYNAMIC_STATE_ that lets command NAME override a pipeline, or nil"
  (car (find (vk-key name) (vk-dynamic-list) :key (lambda (d) (vk-key (cdr d))) :test #'string=)))

(defun vk-state-change-plan (fields &key dynamic (pipeline-cached t))
  "FIELDS: ((group field) ...) that change; DYNAMIC: the VK_DYNAMIC_STATE_
   names the bound pipeline enables; PIPELINE-CACHED: whether a pipeline
   with the new baked state exists. -> (:cost n :commands (names...)
   :pipeline nil, :switch or :create). Each field goes to its cheapest
   allowed writer; a baked field that no enabled dynamic state covers needs
   a pipeline switch."
  (let ((commands nil) (pipeline nil))
    (dolist (gf fields)
      (let* ((f (gfx-find-field (first gf) (second gf)))
             (writers (remove-if-not
                       (lambda (c)
                         (and (not (member (vk-cost-class c) '(:pipeline :create :pass)))
                              (or (gff-binding f)
                                  (let ((d (vk-command-dynamic-state c)))
                                    (and d (member d dynamic :test #'string-equal))))))
                       (vk-field-writers (first gf) (second gf))))
             (best (car (stable-sort (copy-list writers) #'< :key #'vk-cost))))
        (cond ((null best) (setq pipeline (if pipeline-cached :switch :create)))
              ((some (lambda (w) (member w commands :test #'string=)) writers)) ; already chosen
              (t (push best commands)))))
    (setq commands (nreverse commands))
    (list :cost (+ (reduce #'+ (mapcar #'vk-cost commands) :initial-value 0)
                   (case pipeline
                     (:switch (vk-cost "vkCmdBindPipeline"))
                     (:create (+ (vk-cost "vkCmdBindPipeline") (vk-cost "vkCreateGraphicsPipelines")))
                     (t 0)))
          :commands commands :pipeline pipeline)))
