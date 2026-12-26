;;; ob-call-capf-test.el --- Tests for ob-call-capf  -*- lexical-binding: t; -*-

(require 'ert)
(require 'org)
(require 'ob-call-capf)

;;; Helpers

(defconst ob-call-capf-test--blocks
  "#+name: add
#+header: :var x=1 :var y=2
#+begin_src emacs-lisp
(+ x y)
#+end_src

#+name: greet
#+begin_src sh :var who=\"world\"
echo hi $who
#+end_src

#+begin_src sh
echo anonymous
#+end_src
"
  "Org text with two named blocks and one anonymous block.")

(defmacro ob-call-capf-test--with-org (text &rest body)
  "Run BODY in an `org-mode' buffer with the test blocks then TEXT.
Point is left where `|' appears in TEXT (the `|' is removed), or at
the end.  The Library of Babel is empty unless BODY binds it."
  (declare (indent 1))
  `(let ((org-babel-library-of-babel nil))
     (with-temp-buffer
       (org-mode)
       (insert ob-call-capf-test--blocks "\n")
       (let ((start (point)))
         (insert ,text)
         (when (search-backward "|" start t)
           (delete-char 1)))
       ,@body)))

(defun ob-call-capf-test--candidates ()
  "Return the candidates `ob-call-capf' offers at point, sorted."
  (when-let* ((res (ob-call-capf)))
    (sort (all-completions "" (nth 2 res)) #'string<)))

(defun ob-call-capf-test--prop (prop cand)
  "Call capf property PROP with CAND at point."
  (funcall (plist-get (nthcdr 3 (ob-call-capf)) prop) cand))

(defun ob-call-capf-test--complete ()
  "Run `completion-at-point' non-interactively, choosing the sole match."
  (let ((completion-at-point-functions '(ob-call-capf))
        (completion-styles '(basic)))
    (completion-at-point)))

;;; Name completion

(ert-deftest ob-call-capf-test-buffer-names ()
  (ob-call-capf-test--with-org "#+call: "
    (should (equal (ob-call-capf-test--candidates) '("add" "greet")))))

(ert-deftest ob-call-capf-test-bounds-span-name ()
  (ob-call-capf-test--with-org "#+CALL: ad|d()"
    (let ((res (ob-call-capf)))
      (should (equal (buffer-substring (nth 0 res) (nth 1 res)) "add")))))

(ert-deftest ob-call-capf-test-inline-call ()
  (ob-call-capf-test--with-org "Result: call_gr"
    (should (equal (ob-call-capf-test--candidates) '("add" "greet")))))

(ert-deftest ob-call-capf-test-lob-names-shadowed-by-buffer ()
  (ob-call-capf-test--with-org "#+call: "
    (let ((org-babel-library-of-babel
           `((lobby "python" "print(1)" ((:var . "n=3")))
             (add "python" "x + y" nil))))
      (should (equal (ob-call-capf-test--candidates) '("add" "greet" "lobby")))
      (should (equal (ob-call-capf-test--prop :annotation-function "add")
                     " (x=1, y=2)  emacs-lisp"))
      (should (equal (ob-call-capf-test--prop :annotation-function "lobby")
                     " (n=3)  python"))
      (should (eq (ob-call-capf-test--prop :company-kind "add") 'function))
      (should (eq (ob-call-capf-test--prop :company-kind "lobby") 'module)))))

(ert-deftest ob-call-capf-test-skips-malformed-block ()
  (ob-call-capf-test--with-org "#+name: broken
#+begin_src sh :var nodefault
#+end_src

#+call: "
    (should (equal (ob-call-capf-test--candidates) '("add" "greet")))
    (should (equal (ob-call-capf-test--prop :annotation-function "greet")
                   " (who=\"world\")  sh"))))

(ert-deftest ob-call-capf-test-doc-and-location ()
  (ob-call-capf-test--with-org "#+call: "
    (with-current-buffer (ob-call-capf-test--prop :company-doc-buffer "add")
      (should (equal (buffer-string) "(+ x y)")))
    (let ((loc (ob-call-capf-test--prop :company-location "add")))
      (should (eq (car loc) (current-buffer)))
      (should (= (cdr loc) (save-excursion
                             (goto-char (point-min))
                             (search-forward "#+begin_src emacs-lisp")
                             (line-beginning-position)))))))

(ert-deftest ob-call-capf-test-exit-inserts-parens ()
  (ob-call-capf-test--with-org "#+call: gr"
    (ob-call-capf-test--complete)
    (should (equal (buffer-substring (line-beginning-position) (point))
                   "#+call: greet("))
    (should (looking-at ")"))))

(ert-deftest ob-call-capf-test-exit-keeps-existing-parens ()
  (ob-call-capf-test--with-org "#+call: gr|(who=1)"
    (ob-call-capf-test--complete)
    (should (equal (buffer-substring (line-beginning-position)
                                     (line-end-position))
                   "#+call: greet(who=1)"))))

(ert-deftest ob-call-capf-test-outside-call ()
  (ob-call-capf-test--with-org "Just some text"
    (should-not (ob-call-capf)))
  (ob-call-capf-test--with-org "#+name: add"
    (should-not (ob-call-capf))))

;;; Extra entries

(ert-deftest ob-call-capf-test-extra-entries-precedence ()
  (ob-call-capf-test--with-org "#+call: "
    (let ((org-babel-library-of-babel
           '((tool "python" "lob" nil) (lobby "python" "lob" nil)))
          (ob-call-capf-entries-functions
           (list (lambda ()
                   '((tool "sh" "first" ((:var . "n=1")))
                     (add "sh" "extra" nil)))
                 (lambda () '(("tool" "ruby" "second" nil))))))
      (should (equal (ob-call-capf-test--candidates)
                     '("add" "greet" "lobby" "tool")))
      (should (equal (ob-call-capf-test--prop :annotation-function "tool")
                     " (n=1)  sh"))
      (should (equal (ob-call-capf-test--prop :annotation-function "add")
                     " (x=1, y=2)  emacs-lisp"))
      (should (eq (ob-call-capf-test--prop :company-kind "tool") 'module)))))

(ert-deftest ob-call-capf-test-extra-entries-at-point ()
  (ob-call-capf-test--with-org "* One
:PROPERTIES:
:NAME_HERE: here
:END:
#+call: |
* Two
"
    (let ((ob-call-capf-entries-functions
           (list (lambda ()
                   (let ((name (org-entry-get nil "NAME_HERE")))
                     (goto-char (point-min))
                     (and name `((,(intern name) "sh" "" nil))))))))
      (let ((pos (point)))
        (should (member "here" (ob-call-capf-test--candidates)))
        (should (= (point) pos))))))

(ert-deftest ob-call-capf-test-extra-entries-args ()
  (ob-call-capf-test--with-org "#+call: tool("
    (let ((ob-call-capf-entries-functions
           (list (lambda () '((tool "sh" "" ((:var . "env=prod"))))))))
      (should (equal (ob-call-capf-test--candidates) '("env"))))))

(ert-deftest ob-call-capf-test-extra-entries-buffer-local ()
  (ob-call-capf-test--with-org "#+call: "
    (let ((ob-call-capf-entries-functions
           (list (lambda () '((global "sh" "" nil))))))
      (add-hook 'ob-call-capf-entries-functions
                (lambda () '((local "sh" "" nil))) nil t)
      (should (equal (ob-call-capf-test--candidates)
                     '("add" "global" "greet" "local"))))))

(ert-deftest ob-call-capf-test-extra-entries-error-skipped ()
  (ob-call-capf-test--with-org "#+call: "
    (let ((inhibit-message t)
          (debug-on-error nil)
          (ob-call-capf-entries-functions
           (list (lambda () (user-error "Tools file not readable"))
                 (lambda () '((tool "sh" "" nil))))))
      (should (equal (ob-call-capf-test--candidates)
                     '("add" "greet" "tool"))))))

;;; Argument completion

(ert-deftest ob-call-capf-test-args ()
  (ob-call-capf-test--with-org "#+call: add("
    (should (equal (ob-call-capf-test--candidates) '("x" "y")))
    (should (equal (ob-call-capf-test--prop :annotation-function "x") " = 1"))))

(ert-deftest ob-call-capf-test-args-after-comma-and-headers ()
  (ob-call-capf-test--with-org "#+call: add[:session s](x=5, |)"
    (should (equal (ob-call-capf-test--candidates) '("x" "y")))))

(ert-deftest ob-call-capf-test-args-not-in-value ()
  (ob-call-capf-test--with-org "#+call: add(x=|"
    (should-not (ob-call-capf))))

(ert-deftest ob-call-capf-test-args-unknown-block ()
  (ob-call-capf-test--with-org "#+call: nope("
    (should-not (ob-call-capf))))

(ert-deftest ob-call-capf-test-arg-exit-inserts-equals ()
  (ob-call-capf-test--with-org "#+call: add(y|)"
    (ob-call-capf-test--complete)
    (should (equal (buffer-substring (line-beginning-position)
                                     (line-end-position))
                   "#+call: add(y=)"))))

(provide 'ob-call-capf-test)
;;; ob-call-capf-test.el ends here
