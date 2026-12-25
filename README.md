# ob-call-capf

Completion at point for Org Babel calls.

- After `#+call:` or inline `call_`, completes the names of named src blocks
  in the current buffer and in the Library of Babel (buffer blocks shadow
  LOB entries of the same name, as in Org's own resolution).
- Inside the call's parentheses, completes the block's `:var` argument names.
- Candidates are annotated with their signature and language:
  `add (x=1, y=2)  emacs-lisp`.
- Buffer blocks have completion kind `function` and all other entries
  `module`, so icon packages (kind-icon, Company) tell them apart.
- The block body is shown as documentation (`corfu-popupinfo`, Company
  doc buffer), and buffer blocks expose a jump location.
- Choosing a name inserts `()` and leaves point inside; choosing an
  argument inserts `=`.

It is a plain `completion-at-point-functions` entry, so it works with
Corfu, Company (via `company-capf`) and the default `completion-at-point`.
It depends only on Org.

## Setup

With `use-package` (`:vc` needs Emacs 30+):

```elisp
(use-package ob-call-capf
  :vc (:url "https://github.com/kpassapk/ob-call-capf" :rev :newest)
  :hook (org-mode . ob-call-capf-setup))
```

Or, with the package already on your `load-path`:

```elisp
(add-hook 'org-mode-hook #'ob-call-capf-setup)
```

### With Cape

No Cape dependency is needed, but the capf composes with it, e.g. to merge
with other sources:

```elisp
(add-hook 'org-mode-hook
          (lambda ()
            (setq-local completion-at-point-functions
                        (list (cape-capf-super #'ob-call-capf #'cape-dabbrev)))))
```

## Extra entries

`ob-call-capf-entries-functions` lets another package offer callables that
are neither in the buffer nor in the Library of Babel, such as the tools
of the current heading. Each function is called with no arguments, at
point, and returns a list shaped like `org-babel-library-of-babel`:

```elisp
(defun my-entries ()
  '((deploy "sh" "echo $env" ((:var . "env=\"prod\"")))))

(add-hook 'ob-call-capf-entries-functions #'my-entries)
```

Buffer blocks shadow these entries, and these shadow the Library of Babel.
A function that signals an error is reported in the echo area and skipped.

## Development

```sh
make test      # ERT suite (with a watchdog)
make compile   # byte-compile, warnings as errors
```
