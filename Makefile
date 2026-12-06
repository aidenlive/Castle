# Castle. Every target is safe to run from a fresh checkout after `make setup`.
SHELL := /bin/bash
NODE_DIRS := packages/contracts packages/sim tools/site apps/roku
KOTLINC ?= $(shell command -v kotlinc 2>/dev/null || ls /opt/tools/kotlinc/bin/kotlinc 2>/dev/null)
VERSION := $(shell node -p "require('./station.json').version")

.PHONY: setup dev build test validate up down site site-serve dist tokens sim roku android ios e2e shots

setup:                      ## Install every Node package from its lockfile
	@for d in $(NODE_DIRS); do if [ -f $$d/package-lock.json ]; then echo "npm ci: $$d"; (cd $$d && npm ci --no-audit --no-fund) || exit 1; fi; done

dev: sim                    ## The reference receiver, for developing senders

sim:                        ## Reference CRP receiver on :47630
	cd packages/sim && node bin/castle-sim.mjs receiver --ssdp

up:                         ## Start the reference receiver in the background
	@cd packages/sim && (node bin/castle-sim.mjs receiver > ../../.sim.log 2>&1 & echo $$! > ../../.sim.pid) && echo "sim running, log in .sim.log"

down:                       ## Stop the background receiver
	@if [ -f .sim.pid ]; then kill $$(cat .sim.pid) 2>/dev/null || true; rm -f .sim.pid; echo "sim stopped"; fi

tokens:                     ## Regenerate platform token files
	node tools/tokens.mjs

build: site roku            ## Everything that builds without a platform SDK

test:                       ## Unit and contract tests that run anywhere
	cd packages/contracts && npm test
	cd packages/sim && npm test
	@if [ -f apps/roku/package.json ]; then cd apps/roku && npm test; fi
	@if [ -n "$(KOTLINC)" ] && [ -x apps/android/tools/local-core-test/run.sh ]; then apps/android/tools/local-core-test/run.sh; else echo "skip android core: no kotlinc"; fi

validate:                   ## The full gate, in Station order
	node tools/tokens.mjs --check
	@if [ -f tools/site/build.mjs ]; then node tools/site/build.mjs --check && node tools/site/links.mjs; fi
	node tools/logins/check.mjs
	@if [ -f apps/roku/package.json ]; then cd apps/roku && { [ -d node_modules ] || npm ci --no-audit --no-fund; } && npm run validate; fi
	$(MAKE) test

site:                       ## Build public/ and index.html from docs/
	node tools/site/build.mjs

site-serve:                 ## Serve the site on :8080
	node tools/site/serve.mjs

roku:                       ## Package the Roku channel (installs its tools on first run)
	@if [ ! -d apps/roku/node_modules ]; then cd apps/roku && npm ci --no-audit --no-fund; fi
	cd apps/roku && npm run package

android:                    ## Debug APK (needs the Android SDK)
	cd apps/android && ./gradlew assembleDebug

ios:                        ## Unsigned simulator build (needs Xcode and XcodeGen)
	cd apps/ios && xcodegen generate && xcodebuild -scheme Castle -destination 'generic/platform=iOS Simulator' build CODE_SIGNING_ALLOWED=NO

e2e:                        ## Conformance against a receiver: make e2e HOST=192.168.1.40
	cd packages/sim && node bin/castle-sim.mjs conformance --host $(HOST)

shots:                      ## Retake docs/screenshot.png
	node tools/site/layout-check.mjs --final

dist:                       ## dist/castle-<version>.zip of tracked files, with checksum
	@mkdir -p dist && git archive --format=zip --prefix=castle-$(VERSION)/ -o dist/castle-$(VERSION).zip HEAD && (cd dist && sha256sum castle-$(VERSION).zip > castle-$(VERSION).zip.sha256) && echo "dist/castle-$(VERSION).zip"
