;;; ob-call-capf.el --- Completion at point for Babel calls -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kyle S Passarelli

;; Author: Kyle S Passarelli <kyle.passarelli@gmail.com>
;; Assisted-by: Claude:claude-opus-5-5
;; URL: https://github.com/kpassapk/ob-call-capf
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1") (org "9.6"))
;; Keywords: outlines, convenience

;; This package is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation; either version 3, or (at your option)
;; any later version.

;; This package is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with GNU Emacs.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:
;;
;; A `completion-at-point-functions' entry for Org Babel calls.
;;
;; After `#+call:' or inline `call_', it completes the names of the
;; src blocks in the current buffer and in the Library of Babel.
;; Other packages can offer more through
;; `ob-call-capf-entries-functions'.
;; Inside the call's parentheses, it completes the block's `:var'
;; argument names.  Candidates are annotated with their arguments and
;; language; the block body is offered as documentation and buffer
;; blocks as a location (Corfu popupinfo, Company).
;;
;; Enable it in Org buffers with:
;;
;;   (add-hook 'org-mode-hook #'ob-call-capf-setup)

;;; Code:

(require 'cl-lib)
(require 'org)
(require 'ob-core)
(require 'ob-lob)
(require 'org-src)
(require 'seq)
(require 'subr-x)

(defconst ob-call-capf--name-re "[^][ \t\n()]*"
  "Regexp matching a (possibly empty) callable name.")

(defconst ob-call-capf--call-re
  (concat "\\(?:^[ \t]*#\\+call:[ \t]*\\|\\_<call_\\)\\("
          ob-call-capf--name-re "\\)")
  "Regexp matching a call keyword or inline call up to its name.
Group 1 is the name.")

(defconst ob-call-capf--args-re
  (concat ob-call-capf--call-re
          "\\(?:\\[[^]\n]*\\]\\)?([^)\n]*")
  "Regexp matching a call up to a point inside its argument list.")

;;; Candidates

(defvar ob-call-capf-entries-functions nil
  "Abnormal hook returning extra callable entries at point.
Each function is called with no arguments in the buffer being
completed, at point, and returns a list shaped like
`org-babel-library-of-babel': elements (NAME LANG BODY PARAMS ...),
NAME a symbol or a string.  Their names and arguments are completed
along with the others.

Buffer blocks shadow these entries, and these shadow the Library of
Babel.  Among the functions, the first to return a name wins.  A
function that signals an error is reported and skipped.")

(defun ob-call-capf--vars (params)
  "Return the `:var' specs in PARAMS as (NAME . DEFAULT) pairs."
  (delq nil
        (mapcar (lambda (p)
                  (when (and (eq (car p) :var)
                             (string-match "\\`[ \t]*\\([^= \t]+\\)[ \t]*=\\(.*\\)\\'"
                                           (cdr p)))
                    (cons (match-string 1 (cdr p))
                          (string-trim (match-string 2 (cdr p))))))
                params)))

(defun ob-call-capf--entry (info &optional location)
  "Build a candidate plist from Babel INFO and buffer LOCATION.
Entries without a LOCATION are not blocks of the current buffer."
  (list :lang (nth 0 info)
        :body (nth 1 info)
        :vars (ob-call-capf--vars (nth 2 info))
        :location location
        :kind (if location 'function 'module)))

(defun ob-call-capf--buffer-entries ()
  "Return (NAME . PLIST) for each named src block in the current buffer."
  (let ((case-fold-search t)
        entries)
    (org-with-wide-buffer
     (goto-char (point-min))
     (while (re-search-forward org-babel-src-block-regexp nil t)
       (let* ((start (match-beginning 0))
              ;; Org signals on malformed headers (e.g. `:var' without
              ;; a default); skip such blocks rather than fail.
              (info (ignore-errors
                      (save-excursion
                        (goto-char start)
                        (org-babel-get-src-block-info 'no-eval))))
              (name (nth 4 info)))
         (when name
           (push (cons name (ob-call-capf--entry
                             info (cons (current-buffer) start)))
                 entries)))))
    (nreverse entries)))

(defun ob-call-capf--library-entries (library)
  "Return (NAME . PLIST) for each entry of LIBRARY.
LIBRARY is shaped like `org-babel-library-of-babel'."
  (mapcar (lambda (e)
            (cons (format "%s" (car e)) (ob-call-capf--entry (cdr e))))
          library))

(defun ob-call-capf--extra-entries ()
  "Return (NAME . PLIST) from `ob-call-capf-entries-functions'."
  (let (entries)
    (run-hook-wrapped
     'ob-call-capf-entries-functions
     (lambda (function)
       (with-demoted-errors "ob-call-capf: %S"
         (push (save-excursion
                 (save-match-data
                   (ob-call-capf--library-entries (funcall function))))
               entries))
       ;; Returning nil runs the remaining functions.
       nil))
    (apply #'append (nreverse entries))))

(defun ob-call-capf--entries ()
  "Return all callable entries at point.
Buffer blocks shadow those of `ob-call-capf-entries-functions',
which shadow the Library of Babel."
  (seq-uniq (append (ob-call-capf--buffer-entries)
                    (ob-call-capf--extra-entries)
                    (ob-call-capf--library-entries
                     org-babel-library-of-babel))
            (lambda (a b) (equal (car a) (car b)))))

;;; Name completion

(defun ob-call-capf--signature (vars)
  "Return VARS formatted as an argument list."
  (concat "("
          (mapconcat (lambda (v) (format "%s=%s" (car v) (cdr v))) vars ", ")
          ")"))

(defun ob-call-capf--doc-buffer (entry)
  "Return a buffer showing the body of ENTRY, fontified for its language."
  (with-current-buffer (get-buffer-create " *ob-call-capf-doc*")
    (let ((inhibit-read-only t)
          (mode (org-src-get-lang-mode (or (plist-get entry :lang) ""))))
      (erase-buffer)
      (if (fboundp mode)
          (ignore-errors (delay-mode-hooks (funcall mode)))
        (fundamental-mode))
      (insert (or (plist-get entry :body) ""))
      (ignore-errors (font-lock-ensure)))
    (current-buffer)))

(defun ob-call-capf--name-capf (beg end)
  "Return completion data for a call name between BEG and END."
  (let ((entries (ob-call-capf--entries)))
    (cl-flet ((get (cand) (cdr (assoc cand entries))))
      (list beg end (mapcar #'car entries)
            :annotation-function
            (lambda (cand)
              (let ((e (get cand)))
                (format " %s  %s"
                        (ob-call-capf--signature (plist-get e :vars))
                        (or (plist-get e :lang) ""))))
            :company-kind (lambda (cand) (plist-get (get cand) :kind))
            :company-doc-buffer
            (lambda (cand) (ob-call-capf--doc-buffer (get cand)))
            :company-location
            (lambda (cand) (plist-get (get cand) :location))
            :exit-function
            (lambda (_cand status)
              (when (and (eq status 'finished)
                         (not (memq (char-after) '(?\( ?\[))))
                (insert "()")
                (backward-char)))))))

;;; Argument completion

(defun ob-call-capf--arg-capf (name beg end)
  "Return completion data for an argument of call NAME between BEG and END."
  (when-let* ((entry (cdr (assoc name (ob-call-capf--entries))))
              (vars (plist-get entry :vars)))
    (list beg end (mapcar #'car vars)
          :annotation-function
          (lambda (cand) (concat " = " (cdr (assoc cand vars))))
          :company-kind (lambda (_) 'variable)
          :exit-function
          (lambda (_cand status)
            (when (and (eq status 'finished)
                       (not (eq (char-after) ?=)))
              (insert "="))))))

;;; Entry point

;;;###autoload
(defun ob-call-capf ()
  "Complete Babel call names and arguments at point.
For use in `completion-at-point-functions'."
  (let* ((case-fold-search t)
         (pos (point))
         (bol (line-beginning-position))
         (before (buffer-substring-no-properties bol pos)))
    (cond
     ;; Inside the argument list: complete a var name without `=' yet.
     ((string-match (concat ob-call-capf--args-re "\\'") before)
      (let ((name (match-string 1 before))
            (beg (save-excursion (skip-chars-backward "^(, \t") (point))))
        (unless (string-search "=" (buffer-substring beg pos))
          (ob-call-capf--arg-capf
           name beg
           (save-excursion (skip-chars-forward "^)=, \t\n") (point))))))
     ;; On the name.
     ((string-match (concat ob-call-capf--call-re "\\'") before)
      (ob-call-capf--name-capf
       (+ bol (match-beginning 1))
       (save-excursion (skip-chars-forward "^][ \t\n()") (point)))))))

;;;###autoload
(defun ob-call-capf-setup ()
  "Add `ob-call-capf' to the buffer-local completion functions."
  (add-hook 'completion-at-point-functions #'ob-call-capf nil t))

(provide 'ob-call-capf)
;;; ob-call-capf.el ends here
