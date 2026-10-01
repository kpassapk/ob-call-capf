EMACS ?= emacs
# Watchdog: batch ERT can hang on stdin/loops. Kill after TIMEOUT seconds.
TIMEOUT ?= 120

EL := ob-call-capf.el
TEST := ob-call-capf-test.el

BATCH := $(EMACS) --batch -L . \
  --eval "(setq native-comp-enable-subr-trampolines nil)"
WATCHDOG := perl -e 'alarm shift; exec @ARGV' $(TIMEOUT)

.PHONY: test test-% compile clean

## Run full ERT suite (mirrors CI)
test:
	$(WATCHDOG) $(BATCH) \
	  --eval "(require 'ob-call-capf-test)" \
	  -f ert-run-tests-batch-and-exit </dev/null

## Run tests matching a regex: make test-PATTERN
test-%:
	$(WATCHDOG) $(BATCH) \
	  --eval "(require 'ob-call-capf-test)" \
	  --eval "(ert-run-tests-batch-and-exit \"$*\")" </dev/null

## Byte-compile sources, treat warnings as errors
compile:
	$(BATCH) \
	  --eval "(setq byte-compile-error-on-warn t)" \
	  -f batch-byte-compile $(EL) $(TEST)

clean:
	rm -f *.elc
